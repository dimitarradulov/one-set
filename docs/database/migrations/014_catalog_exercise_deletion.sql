BEGIN;

-- Publication deletes catalog-authored exercises and exercise slots that the incoming source no longer lists.
-- Logged session sets keep their references, so a deletion they depend on fails the whole publication.
ALTER FUNCTION public.publish_catalog(text, text, text, jsonb)
  RENAME TO publish_catalog_with_alternating_weeks;

CREATE FUNCTION public.publish_catalog(
  expected_backend_fingerprint text,
  incoming_publication_id text,
  incoming_source_fingerprint text,
  incoming_source jsonb
) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  publication_result text;
  deleted_slot_ids integer[];
  deleted_exercise_ids integer[];
BEGIN
  publication_result := public.publish_catalog_with_alternating_weeks(
    expected_backend_fingerprint, incoming_publication_id, incoming_source_fingerprint, incoming_source
  );

  -- Retrying a superseded publication must not delete content the current source still lists.
  IF NOT EXISTS (
    SELECT 1 FROM public.catalog_state
    WHERE singleton = true AND publication_id = publication_result
  ) THEN
    RETURN publication_result;
  END IF;

  SELECT coalesce(array_agg(slot.id), '{}') INTO deleted_slot_ids
  FROM public.workout_exercises AS slot
  WHERE slot.authoring_key IS NOT NULL
    AND NOT EXISTS (
      SELECT 1
      FROM jsonb_array_elements(incoming_source->'programs') AS program_doc
      CROSS JOIN LATERAL jsonb_array_elements(program_doc->'workouts') AS workout_doc
      CROSS JOIN LATERAL jsonb_array_elements(workout_doc->'exercises') AS slot_doc
      WHERE slot_doc->>'key' = slot.authoring_key
    );

  SELECT coalesce(array_agg(exercise.id), '{}') INTO deleted_exercise_ids
  FROM public.exercises AS exercise
  WHERE exercise.authoring_key IS NOT NULL
    AND NOT EXISTS (
      SELECT 1 FROM jsonb_array_elements(incoming_source->'exercises') AS exercise_doc
      WHERE exercise_doc->>'key' = exercise.authoring_key
    );

  IF cardinality(deleted_slot_ids) = 0 AND cardinality(deleted_exercise_ids) = 0 THEN
    RETURN publication_result;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.workout_session_sets AS logged
    WHERE logged.workout_exercise_id = ANY (deleted_slot_ids)
       OR logged.exercise_id = ANY (deleted_exercise_ids)
  ) THEN
    RAISE EXCEPTION USING MESSAGE = 'CATALOG_DELETION_HAS_HISTORY', ERRCODE = '22000';
  END IF;

  -- Remembered choices for a deleted slot, or naming a deleted replacement, revert to the prescription.
  DELETE FROM public.user_workout_exercises AS saved
  WHERE saved.workout_exercise_id = ANY (deleted_slot_ids)
     OR saved.exercise_id = ANY (deleted_exercise_ids);

  DELETE FROM public.workout_exercises WHERE id = ANY (deleted_slot_ids);
  DELETE FROM public.exercises WHERE id = ANY (deleted_exercise_ids);

  RETURN publication_result;
END;
$$;

COMMIT;

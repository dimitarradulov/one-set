export type JsonObject = Record<string, unknown>;
export interface RepRange { minimum: number; maximum: number }
export interface CatalogExercise extends JsonObject {
  key: string;
  name: string;
  instructions: string;
  stopping_guidance: string;
  warmup_guidance: string;
  rest_seconds: number;
  default_reps: RepRange;
}
export interface CatalogSlot extends JsonObject {
  key: string;
  exercise: string;
  position: number;
  reps: RepRange;
  stopping_guidance?: string;
  scope?: 'reps' | 'each_leg' | 'each_side';
  removed?: boolean;
}
export interface CatalogSuperset {
  first_slot_id: string;
  second_slot_id: string;
}
export interface CatalogWorkout extends JsonObject {
  key: string;
  name: string;
  banner?: string;
  week_parity?: 'odd' | 'even';
  position: number;
  exercises: CatalogSlot[];
  supersets?: CatalogSuperset[];
  removed?: boolean;
}
export interface CatalogProgram extends JsonObject {
  key: string;
  name: string;
  recommended_weeks: number;
  format: string;
  emphasis: string;
  workouts: CatalogWorkout[];
  removed?: boolean;
}
export interface CatalogSource extends JsonObject {
  exercises: CatalogExercise[];
  programs: CatalogProgram[];
}

export function workoutsInWeek(workouts: CatalogWorkout[], parity: 'odd' | 'even'): CatalogWorkout[] {
  return workouts.filter(workout => !workout.removed && (workout.week_parity === undefined || workout.week_parity === parity));
}

export function isObject(value: unknown): value is JsonObject {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function isNonEmpty(value: unknown): value is string {
  return typeof value === 'string' && value.trim().length > 0;
}

function isPositiveInteger(value: unknown): value is number {
  return typeof value === 'number' && Number.isInteger(value) && value > 0;
}

function isKey(value: unknown): value is string {
  return isNonEmpty(value) && /^[a-z0-9][a-z0-9_-]*$/.test(value);
}

const exerciseVideoKeyPattern = /^exercise-videos\/([a-z0-9][a-z0-9_-]*)\/[0-9a-f]{64}\.mp4$/;

/** ADR 0003: the content-addressed key of an exercise video, from its exercise key and SHA-256 hex. */
export function exerciseVideoKey(exerciseKey: string, sha256: string): string {
  return `exercise-videos/${exerciseKey}/${sha256}.mp4`;
}

/** ADR 0003: an exercise video key is `exercise-videos/<exercise key>/<sha256 hex>.mp4`, or absent. */
function exerciseVideoKeyError(value: unknown, exerciseKey: unknown): string | undefined {
  if (value === undefined || value === null) return undefined;
  const expected = `video_key must be ${exerciseVideoKey(String(exerciseKey), '<64 lowercase hex>')} when supplied`;
  if (typeof value !== 'string') return expected;
  const match = exerciseVideoKeyPattern.exec(value);
  if (!match) return expected;
  if (match[1] !== exerciseKey) return `video_key belongs to exercise ${match[1]}; ${expected}`;
  return undefined;
}

const exerciseThumbnailKeyPattern = /^exercise-thumbnails\/([a-z0-9][a-z0-9_-]*)\/[0-9a-f]{64}\.jpg$/;

/** The content-addressed key of an exercise thumbnail, stored and served like a video (ADR 0003). */
export function exerciseThumbnailKey(exerciseKey: string, sha256: string): string {
  return `exercise-thumbnails/${exerciseKey}/${sha256}.jpg`;
}

/** An exercise thumbnail key is `exercise-thumbnails/<exercise key>/<sha256 hex>.jpg`, or absent. */
function exerciseThumbnailKeyError(value: unknown, exerciseKey: unknown): string | undefined {
  if (value === undefined || value === null) return undefined;
  const expected = `thumbnail_key must be ${exerciseThumbnailKey(String(exerciseKey), '<64 lowercase hex>')} when supplied`;
  if (typeof value !== 'string') return expected;
  const match = exerciseThumbnailKeyPattern.exec(value);
  if (!match) return expected;
  if (match[1] !== exerciseKey) return `thumbnail_key belongs to exercise ${match[1]}; ${expected}`;
  return undefined;
}

function asObjects(value: unknown): JsonObject[] | undefined {
  return Array.isArray(value) && value.every(isObject) ? value : undefined;
}

function canonicalJSON(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(canonicalJSON).join(',')}]`;
  if (isObject(value)) {
    const fields = Object.entries(value).sort(([left], [right]) => left < right ? -1 : left > right ? 1 : 0);
    return `{${fields.map(([key, field]) => `${JSON.stringify(key)}:${canonicalJSON(field)}`).join(',')}}`;
  }
  return JSON.stringify(value) ?? 'null';
}

function range(value: unknown): value is RepRange {
  return isObject(value) && isPositiveInteger(value.minimum) && isPositiveInteger(value.maximum)
    && value.maximum >= value.minimum && value.maximum <= 100;
}

function addUniqueKeyErrors(values: JsonObject[], label: string, errors: string[]): void {
  const seen = new Set<string>();
  for (const value of values) {
    if (!isKey(value.key)) errors.push(`${label} entry needs a stable lowercase key`);
    else if (seen.has(value.key)) errors.push(`${label} has duplicate key ${value.key}`);
    else seen.add(value.key);
  }
}

function checkOrdered(values: JsonObject[], label: string, errors: string[]): void {
  const positions: number[] = [];
  for (const value of values) {
    if (value.removed === true) continue;
    if (!isPositiveInteger(value.position)) errors.push(`${label} needs a positive position`);
    else positions.push(value.position);
  }
  positions.sort((first, second) => first - second);
  positions.forEach((position, index) => {
    if (position !== index + 1) errors.push(`${label} positions must be consecutive starting at 1`);
  });
}

function checkSupersets(value: unknown, slots: CatalogSlot[], label: string, errors: string[]): void {
  if (value === undefined) return;
  const pairs = asObjects(value);
  if (!pairs) {
    errors.push(`${label} supersets must be a list of pairs`);
    return;
  }
  const positions = new Map(slots.filter(slot => slot.removed !== true).map(slot => [slot.key, slot.position]));
  const membership = new Set<string>();
  for (const { first_slot_id: first, second_slot_id: second } of pairs) {
    const firstPosition = typeof first === 'string' ? positions.get(first) : undefined;
    const secondPosition = typeof second === 'string' ? positions.get(second) : undefined;
    if (typeof first !== 'string' || typeof second !== 'string' || first === second ||
        firstPosition === undefined || secondPosition !== firstPosition + 1) {
      errors.push(`${label} superset must reference two adjacent active slots in workout order`);
      continue;
    }
    if (membership.has(first) || membership.has(second)) {
      errors.push(`${label} superset overlaps another pair`);
    }
    membership.add(first);
    membership.add(second);
  }
}

function previousEntries(source: CatalogSource | undefined): {
  programs: Map<string, CatalogProgram>;
  workouts: Map<string, { program: CatalogProgram; workout: CatalogWorkout }>;
  slots: Map<string, { workout: CatalogWorkout; slot: CatalogSlot }>;
  exercises: Map<string, CatalogExercise>;
} {
  const programs = new Map<string, CatalogProgram>();
  const workouts = new Map<string, { program: CatalogProgram; workout: CatalogWorkout }>();
  const slots = new Map<string, { workout: CatalogWorkout; slot: CatalogSlot }>();
  const exercises = new Map<string, CatalogExercise>();
  for (const exercise of source?.exercises ?? []) exercises.set(exercise.key, exercise);
  for (const program of source?.programs ?? []) {
    programs.set(program.key, program);
    for (const workout of program.workouts) {
      workouts.set(workout.key, { program, workout });
      for (const slot of workout.exercises) slots.set(slot.key, { workout, slot });
    }
  }
  return { programs, workouts, slots, exercises };
}

function programDetails(program: CatalogProgram): Omit<CatalogProgram, 'workouts'> {
  const { workouts: _workouts, ...details } = program;
  return details;
}

function workoutDetails(workout: CatalogWorkout): Omit<CatalogWorkout, 'exercises' | 'supersets'> {
  const { exercises: _exercises, supersets: _supersets, ...details } = workout;
  return details;
}

function changedFields(previous: JsonObject, next: JsonObject, excluding: string[]): string[] {
  const ignored = new Set(excluding);
  const keys = new Set([...Object.keys(previous), ...Object.keys(next)]);
  return [...keys].filter(key => !ignored.has(key) && canonicalJSON(previous[key]) !== canonicalJSON(next[key])).sort();
}

export function validateCatalogSource(
  value: unknown,
  previous?: CatalogSource,
): { catalog?: CatalogSource; errors: string[] } {
  const errors: string[] = [];
  if (!isObject(value)) return { errors: ['catalog must be an object'] };
  const rawExercises = asObjects(value.exercises);
  const rawPrograms = asObjects(value.programs);
  if (!rawExercises) errors.push('exercises must be a list of objects');
  if (!rawPrograms || rawPrograms.length === 0) errors.push('programs must be a non-empty list of objects');
  if (!rawExercises || !rawPrograms) return { errors };

  addUniqueKeyErrors(rawExercises, 'exercise', errors);
  addUniqueKeyErrors(rawPrograms, 'program', errors);
  const exerciseKeys = new Set(rawExercises.filter(item => isKey(item.key)).map(item => String(item.key)));

  for (const exercise of rawExercises) {
    const label = `exercise ${String(exercise.key ?? '<missing>')}`;
    if (!isKey(exercise.key)) errors.push(`${label} needs a stable lowercase key`);
    for (const field of ['name', 'instructions', 'stopping_guidance', 'warmup_guidance']) {
      if (!isNonEmpty(exercise[field])) errors.push(`${label} needs ${field}`);
    }
    if (!isPositiveInteger(exercise.rest_seconds)) errors.push(`${label} needs positive rest_seconds`);
    if (!range(exercise.default_reps)) errors.push(`${label} needs positive default_reps bounds (maximum 100)`);
    const videoKeyError = exerciseVideoKeyError(exercise.video_key, exercise.key);
    if (videoKeyError) errors.push(`${label} ${videoKeyError}`);
    const thumbnailKeyError = exerciseThumbnailKeyError(exercise.thumbnail_key, exercise.key);
    if (thumbnailKeyError) errors.push(`${label} ${thumbnailKeyError}`);
  }

  const programs: CatalogProgram[] = [];
  const workoutRows: JsonObject[] = [];
  const slotRows: JsonObject[] = [];
  for (const program of rawPrograms) {
    const label = `program ${String(program.key ?? '<missing>')}`;
    if (!isKey(program.key)) errors.push(`${label} needs a stable lowercase key`);
    for (const field of ['name', 'format', 'emphasis']) {
      if (!isNonEmpty(program[field])) errors.push(`${label} needs ${field}`);
    }
    if (!isPositiveInteger(program.recommended_weeks)) errors.push(`${label} needs positive recommended_weeks`);
    if (program.removed !== undefined && typeof program.removed !== 'boolean') {
      errors.push(`${label} removed must be true or false`);
    }
    const rawWorkouts = asObjects(program.workouts);
    if (!rawWorkouts || rawWorkouts.length === 0) {
      errors.push(`${label} needs a non-empty workouts list`);
      continue;
    }
    addUniqueKeyErrors(rawWorkouts, `${label} workout`, errors);
    checkOrdered(rawWorkouts, `${label} workout`, errors);
    const workouts: CatalogWorkout[] = [];
    for (const workout of rawWorkouts) {
      const workoutLabel = `workout ${String(workout.key ?? '<missing>')}`;
      if (!isKey(workout.key)) errors.push(`${workoutLabel} needs a stable lowercase key`);
      if (!isNonEmpty(workout.name)) errors.push(`${workoutLabel} needs a name`);
      if (workout.banner !== undefined && !isKey(workout.banner)) {
        errors.push(`${workoutLabel} banner must be a stable lowercase key when supplied`);
      }
      if (workout.removed !== undefined && typeof workout.removed !== 'boolean') {
        errors.push(`${workoutLabel} removed must be true or false`);
      }
      if (workout.week_parity !== undefined && workout.week_parity !== 'odd' && workout.week_parity !== 'even') {
        errors.push(`${workoutLabel} week_parity must be odd or even when supplied`);
      }
      const rawSlots = asObjects(workout.exercises);
      // A removed workout may lose its last slot when that slot's exercise is deleted.
      if (!rawSlots || (rawSlots.length === 0 && workout.removed !== true)) {
        errors.push(`${workoutLabel} needs a non-empty exercises list`);
        continue;
      }
      addUniqueKeyErrors(rawSlots, `${workoutLabel} slot`, errors);
      checkOrdered(rawSlots, `${workoutLabel} slot`, errors);
      const slots: CatalogSlot[] = [];
      for (const slot of rawSlots) {
        const slotLabel = `slot ${String(slot.key ?? '<missing>')}`;
        if (!isKey(slot.key)) errors.push(`${slotLabel} needs a stable lowercase key`);
        if (!isKey(slot.exercise) || !exerciseKeys.has(String(slot.exercise))) {
          errors.push(`${slotLabel} references an unknown exercise`);
        }
        if (slot.removed !== undefined && typeof slot.removed !== 'boolean') {
          errors.push(`${slotLabel} removed must be true or false`);
        }
        if (slot.scope !== undefined && !['reps', 'each_leg', 'each_side'].includes(String(slot.scope))) {
          errors.push(`${slotLabel} scope must be reps, each_leg, or each_side`);
        }
        if (slot.stopping_guidance !== undefined
          && (!isNonEmpty(slot.stopping_guidance) || (slot.stopping_guidance as string).length > 2000)) {
          errors.push(`${slotLabel} stopping_guidance must be non-empty and at most 2000 characters`);
        }
        if (!range(slot.reps)) errors.push(`${slotLabel} needs positive rep bounds (maximum 100)`);
        slots.push(slot as unknown as CatalogSlot);
      }
      checkSupersets(workout.supersets, slots, workoutLabel, errors);
      workouts.push({ ...workout, exercises: slots } as unknown as CatalogWorkout);
      workoutRows.push(workout);
      slotRows.push(...rawSlots);
    }
    const oddCount = workoutsInWeek(workouts, 'odd').length;
    const evenCount = workoutsInWeek(workouts, 'even').length;
    if (program.removed !== true || oddCount > 0 || evenCount > 0) {
      if (oddCount < 1 || oddCount > 5 || evenCount !== oddCount) {
        errors.push(`${label} must have the same number of active workouts (one to five) in odd and even weeks`);
      }
    }
    programs.push({ ...program, workouts } as unknown as CatalogProgram);
  }
  addUniqueKeyErrors(workoutRows, 'workout', errors);
  addUniqueKeyErrors(slotRows, 'slot', errors);

  const catalog = {
    ...value,
    exercises: rawExercises as unknown as CatalogExercise[],
    programs,
  } as CatalogSource;

  if (previous) {
    const before = previousEntries(previous);
    const after = previousEntries(catalog);
    for (const [key] of before.programs) {
      if (!after.programs.has(key)) errors.push(`previously published program ${key} is missing; mark it removed explicitly`);
    }
    for (const [key, entry] of before.workouts) {
      const replacement = after.workouts.get(key);
      if (!replacement) errors.push(`previously published workout ${key} is missing; mark it removed explicitly`);
      else if (replacement.program.key !== entry.program.key) {
        errors.push(`workout key ${key} cannot move to a different program`);
      } else if (replacement.workout.week_parity !== entry.workout.week_parity) {
        errors.push(`workout key ${key} cannot change its training-week parity`);
      }
    }
    for (const [key, entry] of before.slots) {
      const replacement = after.slots.get(key);
      if (!replacement) {
        // A slot may disappear only with its deleted exercise, after an earlier publication removed it.
        if (entry.slot.removed !== true || after.exercises.has(entry.slot.exercise)) {
          errors.push(`previously published slot ${key} is missing; mark it removed explicitly`);
        }
      } else if (replacement.slot.exercise !== entry.slot.exercise) {
        errors.push(`slot key ${key} cannot be reused for a different exercise`);
      } else if (replacement.workout.key !== entry.workout.key) {
        errors.push(`slot key ${key} cannot move to a different workout`);
      }
    }
    // Deleting a shared exercise is allowed; slot validation above rejects any remaining reference to it,
    // and publication refuses the deletion while logged sets still reference it.
  }

  return { catalog, errors };
}

export function diffCatalog(previous: CatalogSource | undefined, next: CatalogSource): {
  changes: Array<{
    kind: string;
    program_key?: string;
    program_name?: string;
    workout_key?: string;
    workout_name?: string;
    name?: string;
    detail?: string;
  }>;
  affectedPrograms: string[];
} {
  const before = previousEntries(previous);
  const after = previousEntries(next);
  const changes: Array<{
    kind: string;
    program_key?: string;
    program_name?: string;
    workout_key?: string;
    workout_name?: string;
    name?: string;
    detail?: string;
  }> = [];
  const affected = new Map<string, string>();
  const includeAffected = (program: CatalogProgram) => {
    affected.set(program.key, `${program.name} (${program.key})`);
  };
  const addChange = (
    kind: string,
    program: CatalogProgram | undefined,
    workout: CatalogWorkout | undefined,
    name: string | undefined,
    detail?: string,
  ) => {
    changes.push({
      kind,
      ...(program ? { program_key: program.key, program_name: program.name } : {}),
      ...(workout ? { workout_key: workout.key, workout_name: workout.name } : {}),
      ...(name ? { name } : {}),
      ...(detail ? { detail } : {}),
    });
    if (program) includeAffected(program);
  };

  for (const program of next.programs) {
    const oldProgram = before.programs.get(program.key);
    if (!oldProgram) {
      addChange('add program', program, undefined, program.name);
    } else if (oldProgram.removed !== true && program.removed === true) {
      addChange('remove program', program, undefined, program.name);
    } else if (oldProgram.removed === true && program.removed !== true) {
      addChange('restore program', program, undefined, program.name);
    } else if (canonicalJSON(programDetails(oldProgram)) !== canonicalJSON(programDetails(program))) {
      addChange('update program', program, undefined, program.name,
        `Changed fields: ${changedFields(programDetails(oldProgram), programDetails(program), []).join(', ')}`);
    }
  }

  for (const [key, entry] of before.workouts) {
    if (!after.workouts.has(key)) addChange('remove workout', entry.program, entry.workout, entry.workout.name);
  }
  for (const [key, entry] of after.workouts) {
    const oldEntry = before.workouts.get(key);
    if (!oldEntry) {
      addChange('add workout', entry.program, entry.workout, entry.workout.name);
    } else if (oldEntry.workout.removed !== true && entry.workout.removed === true) {
      addChange('remove workout', entry.program, entry.workout, entry.workout.name);
    } else if (oldEntry.workout.removed === true && entry.workout.removed !== true) {
      addChange('restore workout', entry.program, entry.workout, entry.workout.name);
    } else if (canonicalJSON(workoutDetails(oldEntry.workout)) !== canonicalJSON(workoutDetails(entry.workout))) {
      addChange('update workout', entry.program, entry.workout, entry.workout.name,
        `Changed fields: ${changedFields(workoutDetails(oldEntry.workout), workoutDetails(entry.workout), []).join(', ')}`);
    }
  }

  const describePair = (pair: CatalogSuperset, entries: ReturnType<typeof previousEntries>) =>
    [pair.first_slot_id, pair.second_slot_id].map(key => {
      const exerciseKey = entries.slots.get(key)?.slot.exercise;
      return exerciseKey ? entries.exercises.get(exerciseKey)?.name ?? exerciseKey : key;
    }).join(' + ');
  const pairKey = (pair: CatalogSuperset) => JSON.stringify([pair.first_slot_id, pair.second_slot_id]);
  for (const [key, entry] of before.workouts) {
    const nextPairs = new Set(after.workouts.get(key)?.workout.supersets?.map(pairKey));
    for (const pair of entry.workout.supersets ?? []) {
      if (!nextPairs.has(pairKey(pair))) {
        addChange('unpair superset', entry.program, entry.workout, describePair(pair, before));
      }
    }
  }
  for (const [key, entry] of after.workouts) {
    const previousPairs = new Set(before.workouts.get(key)?.workout.supersets?.map(pairKey));
    for (const pair of entry.workout.supersets ?? []) {
      if (!previousPairs.has(pairKey(pair))) {
        addChange('add superset', entry.program, entry.workout, describePair(pair, after));
      }
    }
  }

  for (const [key, entry] of before.slots) {
    if (!after.slots.has(key)) {
      const parent = before.workouts.get(entry.workout.key);
      addChange(entry.slot.removed === true ? 'delete exercise slot' : 'remove exercise slot',
        parent?.program, entry.workout, entry.slot.key,
        `Exercise ${entry.slot.exercise}`);
    }
  }
  for (const [key, entry] of after.slots) {
    const oldEntry = before.slots.get(key);
    const parent = after.workouts.get(entry.workout.key);
    if (!oldEntry) {
      addChange('add exercise slot', parent?.program, entry.workout, entry.slot.key,
        `Exercise ${entry.slot.exercise}`);
    } else if (oldEntry.slot.removed !== true && entry.slot.removed === true) {
      addChange('remove exercise slot', parent?.program, entry.workout, entry.slot.key,
        `Exercise ${entry.slot.exercise}`);
    } else if (oldEntry.slot.removed === true && entry.slot.removed !== true) {
      addChange('restore exercise slot', parent?.program, entry.workout, entry.slot.key,
        `Exercise ${entry.slot.exercise}`);
    } else if (canonicalJSON(oldEntry.slot) !== canonicalJSON(entry.slot)) {
      addChange('update exercise slot', parent?.program, entry.workout, entry.slot.key,
        `Exercise ${entry.slot.exercise}; changed fields: ${changedFields(oldEntry.slot, entry.slot, []).join(', ')}`);
    }
  }

  for (const exercise of next.exercises) {
    const oldExercise = before.exercises.get(exercise.key);
    if (!oldExercise) {
      addChange('add shared exercise', undefined, undefined, exercise.name,
        `Added shared exercise ${exercise.key}`);
    } else if (canonicalJSON(oldExercise) !== canonicalJSON(exercise)) {
      const impacted = new Map<string, CatalogProgram>();
      for (const program of [...(previous?.programs ?? []), ...next.programs]) {
        const currentUse = program.removed !== true && program.workouts.some(workout =>
          workout.removed !== true && workout.exercises.some(slot =>
            slot.removed !== true && slot.exercise === exercise.key));
        if (currentUse) {
          impacted.set(program.key, program);
        }
      }
      const detail = `Changed fields: ${changedFields(oldExercise, exercise, []).join(', ')}`;
      if (impacted.size === 0) addChange('update shared exercise', undefined, undefined, exercise.name, detail);
      else for (const program of impacted.values()) {
        addChange('update shared exercise', program, undefined, exercise.name, detail);
      }
    }
  }

  for (const [key, oldExercise] of before.exercises) {
    if (!after.exercises.has(key)) {
      addChange('delete shared exercise', undefined, undefined, oldExercise.name, `Deleted shared exercise ${key}`);
    }
  }

  for (const [key, oldProgram] of before.programs) if (!after.programs.has(key)) includeAffected(oldProgram);
  return { changes, affectedPrograms: [...affected.values()].sort() };
}

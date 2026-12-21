import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { mkdtemp, readFile, readdir, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { promisify } from 'node:util';
import { parse } from 'yaml';
import { validateCatalogSource } from '../src/catalog-validation.js';
import { generateBundledSwift } from '../src/catalog-generation.js';

const execute = promisify(execFile);

test('the authored programs generate the bundled catalog without losing prescriptions', async () => {
  const output = await mkdtemp(join(tmpdir(), 'oneset-catalog-source-'));
  const generatedSwift = join(output, 'BundledProgramCatalog.swift');
  try {
    await execute(process.execPath, [
      '--import', 'tsx', 'scripts/catalog.ts', 'generate-bundled',
      '--source', 'catalog', '--output', generatedSwift,
    ], { cwd: process.cwd() });

    const expectedCounts: Record<string, number> = {
      'full-body': 21,
      'upper-lower': 22,
      'push-pull-legs': 19,
      'bro-split': 25,
      'minimalist-full-body': 12,
      'v-taper': 19,
      powerhouse: 20,
      'classic-physique': 19,
      'free-weight-full-body': 18,
      'machine-full-body': 22,
      'hit-upper-lower-rotation': 14,
      'heavy-upper-mass': 11,
    };
    const programFiles = (await readdir('catalog/programs')).filter(file => file.endsWith('.yaml')).sort();
    assert.equal(programFiles.length, Object.keys(expectedCounts).length);
    const programs = await Promise.all(programFiles.map(async file => parse(
      await readFile(join('catalog/programs', file), 'utf8'),
    ) as { key: string; recommended_weeks: number; workouts: Array<{ banner?: string; exercises: Array<{ removed?: boolean }> }> }));
    assert.deepEqual(programs.map(program => program.key), Object.keys(expectedCounts));
    for (const program of programs) {
      assert.equal(program.recommended_weeks, 8);
      assert.equal(program.workouts.flatMap(workout => workout.exercises).filter(slot => !slot.removed).length, expectedCounts[program.key]);
    }
    const workouts = programs.flatMap(program => program.workouts);
    assert.equal(workouts.length, 38);
    assert.ok(workouts.every(workout => typeof workout.banner === 'string'));
    assert.deepEqual([...new Set(workouts.map(workout => workout.banner))].sort(), [
      'arms', 'back-pull', 'chest-push', 'general-gym', 'lower-body', 'shoulders', 'upper-body',
    ]);
    const exerciseDocument = parse(await readFile('catalog/exercises.yaml', 'utf8')) as {
      exercises: Array<Record<string, unknown>>;
    };
    assert.equal(exerciseDocument.exercises.length, 436);
    for (const exercise of exerciseDocument.exercises) {
      assert.equal(typeof exercise.instructions, 'string');
      assert.equal(typeof exercise.stopping_guidance, 'string');
      assert.equal(typeof exercise.warmup_guidance, 'string');
      assert.equal(typeof exercise.rest_seconds, 'number');
      assert.ok(exercise.default_reps);
      if (exercise.video_key !== undefined) {
        assert.match(String(exercise.video_key), new RegExp(`^exercise-videos/${exercise.key}/[0-9a-f]{64}\\.mp4$`));
      }
    }
    const source = await readFile('catalog/programs/10-machine-full-body.yaml', 'utf8');
    const generated = await readFile(generatedSwift, 'utf8');
    const checkedIn = await readFile('../OneSet/Services/Catalog/BundledProgramCatalog.swift', 'utf8');
    assert.match(source, /recommended_weeks: 8/);
    assert.match(generated, /id: "full-body"/);
    assert.match(generated, /id: "machine-full-body"/);
    assert.match(generated, /stoppingGuidance:/);
    assert.ok(generated.includes('banner: "lower-body"'));
    assert.equal(generated, checkedIn);
  } finally {
    await rm(output, { recursive: true, force: true });
  }
});

test('catalog validation preserves a valid banner identifier unknown to this app release', async () => {
  const programFiles = (await readdir('catalog/programs')).filter(file => file.endsWith('.yaml')).sort();
  const programs = await Promise.all(programFiles.map(async file => parse(
    await readFile(join('catalog/programs', file), 'utf8'),
  ) as Record<string, unknown>));
  const workout = (programs[0]!.workouts as Array<Record<string, unknown>>)[0]!;
  workout.banner = 'future-theme-v2';
  const exercises = parse(await readFile('catalog/exercises.yaml', 'utf8')) as Record<string, unknown>;
  const result = validateCatalogSource({ exercises: exercises.exercises, programs });
  assert.deepEqual(result.errors, []);
  assert.equal(result.catalog?.programs[0]?.workouts[0]?.banner, 'future-theme-v2');
});

test('catalog supersets require two adjacent active slots in workout order', async () => {
  const exercises = parse(await readFile('catalog/exercises.yaml', 'utf8')).exercises;
  const program = parse(await readFile('catalog/programs/01-full-body.yaml', 'utf8'));
  const source = { exercises, programs: [program] };
  const [workout, otherWorkout] = program.workouts;
  const [first, second, third] = workout.exercises;
  const pair = (a: string, b: string) => ({ first_slot_id: a, second_slot_id: b });

  assert.deepEqual(validateCatalogSource(source).errors, []);
  workout.supersets = [pair(first.key, second.key)];
  const validation = validateCatalogSource(source);
  assert.deepEqual(validation.errors, []);
  assert.match(generateBundledSwift(validation.catalog!), /SupersetPair\(firstSlotID:/);

  for (const invalid of [
    [pair(first.key, first.key)],
    [pair(second.key, first.key)],
    [pair(first.key, third.key)],
    [pair(first.key, otherWorkout.exercises[0].key)],
    [pair(first.key, second.key), pair(second.key, third.key)],
  ]) {
    workout.supersets = invalid;
    assert.ok(validateCatalogSource(source).errors.some(error => error.includes('superset')));
  }
  workout.supersets = [pair(first.key, second.key)];
  second.removed = true;
  assert.ok(validateCatalogSource(source).errors.some(error => error.includes('superset')));
});

test('exercise video keys must name the same exercise and a content hash', async () => {
  const exercises = parse(await readFile('catalog/exercises.yaml', 'utf8')).exercises;
  const program = parse(await readFile('catalog/programs/01-full-body.yaml', 'utf8'));
  const source = { exercises, programs: [program] };
  const [exercise, other] = exercises;
  const hash = 'a'.repeat(32) + '0123456789abcdef'.repeat(2);

  exercise.video_key = `exercise-videos/${exercise.key}/${hash}.mp4`;
  const validation = validateCatalogSource(source);
  assert.deepEqual(validation.errors, []);
  assert.ok(generateBundledSwift(validation.catalog!).includes(`videoKey: "exercise-videos/${exercise.key}/${hash}.mp4"`));

  for (const invalid of [
    '',
    `videos/${exercise.key}/${hash}.mp4`,
    `/exercise-videos/${exercise.key}/${hash}.mp4`,
    `https://media.oneset.dev/exercise-videos/${exercise.key}/${hash}.mp4`,
    `exercise-videos/${other.key}/${hash}.mp4`,
    `exercise-videos/${exercise.key}/${hash.toUpperCase()}.mp4`,
    `exercise-videos/${exercise.key}/${'g'.repeat(64)}.mp4`,
    `exercise-videos/${exercise.key}/${hash.slice(1)}.mp4`,
    `exercise-videos/${exercise.key}/${hash}0.mp4`,
    `exercise-videos/${exercise.key}/${hash}.mov`,
    `exercise-videos/${exercise.key}/${hash}.mp4 `,
    `exercise-videos/${exercise.key}/extra/${hash}.mp4`,
    42,
  ]) {
    exercise.video_key = invalid;
    const errors = validateCatalogSource(source).errors;
    assert.ok(
      errors.some(error => error.startsWith(`exercise ${exercise.key} video_key`)),
      `expected ${JSON.stringify(invalid)} to be rejected, got ${JSON.stringify(errors)}`,
    );
  }

  exercise.video_key = `exercise-videos/${other.key}/${hash}.mp4`;
  assert.ok(validateCatalogSource(source).errors.some(error => error.includes(`belongs to exercise ${other.key}`)));

  delete exercise.video_key;
  assert.deepEqual(validateCatalogSource(source).errors, []);
});

test('exercise thumbnail keys must name the same exercise and a content hash', async () => {
  const exercises = parse(await readFile('catalog/exercises.yaml', 'utf8')).exercises;
  const program = parse(await readFile('catalog/programs/01-full-body.yaml', 'utf8'));
  const source = { exercises, programs: [program] };
  const [exercise, other] = exercises;
  const hash = 'b'.repeat(32) + '0123456789abcdef'.repeat(2);

  exercise.thumbnail_key = `exercise-thumbnails/${exercise.key}/${hash}.jpg`;
  const validation = validateCatalogSource(source);
  assert.deepEqual(validation.errors, []);
  assert.ok(generateBundledSwift(validation.catalog!)
    .includes(`thumbnailKey: "exercise-thumbnails/${exercise.key}/${hash}.jpg"`));

  for (const invalid of [
    '',
    `exercise-videos/${exercise.key}/${hash}.jpg`,
    `exercise-thumbnails/${exercise.key}/${hash}.png`,
    `exercise-thumbnails/${exercise.key}/${hash.toUpperCase()}.jpg`,
    `exercise-thumbnails/${exercise.key}/${hash.slice(1)}.jpg`,
    `https://media.oneset.dev/exercise-thumbnails/${exercise.key}/${hash}.jpg`,
    42,
  ]) {
    exercise.thumbnail_key = invalid;
    const errors = validateCatalogSource(source).errors;
    assert.ok(
      errors.some(error => error.startsWith(`exercise ${exercise.key} thumbnail_key`)),
      `expected ${JSON.stringify(invalid)} to be rejected, got ${JSON.stringify(errors)}`,
    );
  }

  exercise.thumbnail_key = `exercise-thumbnails/${other.key}/${hash}.jpg`;
  assert.ok(validateCatalogSource(source).errors.some(error => error.includes(`belongs to exercise ${other.key}`)));

  delete exercise.thumbnail_key;
  assert.deepEqual(validateCatalogSource(source).errors, []);
});

test('every MoveKit link names a catalog exercise once', async () => {
  const exercises = parse(await readFile('catalog/exercises.yaml', 'utf8')).exercises as Array<{ key: string }>;
  const links = parse(await readFile('catalog/movekit.yaml', 'utf8')).exercises as Record<string, unknown>;
  const keys = new Set(exercises.map(exercise => exercise.key));
  assert.ok(Object.keys(links).length > 0);
  for (const [exercise, slug] of Object.entries(links)) {
    assert.ok(keys.has(exercise), `movekit.yaml links unknown exercise ${exercise}`);
    assert.match(String(slug), /^[a-z0-9][a-z0-9-]*$/, `movekit.yaml has a malformed slug for ${exercise}`);
  }
});

test('a removed workout may lose its last slot when that slot\'s exercise is deleted', async () => {
  const exercises = parse(await readFile('catalog/exercises.yaml', 'utf8')).exercises;
  const program = parse(await readFile('catalog/programs/01-full-body.yaml', 'utf8'));
  const [template] = program.workouts;
  const retired = { ...exercises[0], key: 'retired-exercise', name: 'Retired Exercise' };
  delete retired.video_key;
  delete retired.thumbnail_key;
  const retiredWorkout = {
    ...template, key: 'full-body-retired', name: 'Retired', removed: true, supersets: undefined,
    exercises: [{ ...template.exercises[0], key: 'full-body-retired-slot', exercise: 'retired-exercise',
      position: 1, removed: true }],
  };
  delete retiredWorkout.supersets;
  const previous = validateCatalogSource({
    exercises: [...exercises, retired],
    programs: [{ ...program, workouts: [...program.workouts, retiredWorkout] }],
  });
  assert.deepEqual(previous.errors, []);

  const emptied = { ...retiredWorkout, exercises: [] };
  assert.deepEqual(validateCatalogSource({ exercises, programs: [{ ...program,
    workouts: [...program.workouts, emptied] }] }, previous.catalog).errors, []);

  const activeEmpty = { ...emptied, removed: false };
  assert.ok(validateCatalogSource({ exercises, programs: [{ ...program,
    workouts: [...program.workouts, activeEmpty] }] }).errors
    .some(error => error.includes('needs a non-empty exercises list')));
});

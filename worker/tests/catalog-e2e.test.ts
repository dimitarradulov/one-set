import { after, test } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { once } from 'node:events';
import { cp, mkdtemp, readFile, readdir, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { createHash } from 'node:crypto';
import { PGlite } from '@electric-sql/pglite';
import { exportSPKI, generateKeyPair, SignJWT } from 'jose';
import { handleCatalogRequest, type CatalogDatabase } from '../src/catalog.ts';
import { handleSetupRequest as handleSetup, type SetupConfiguration, type SetupDatabase, type SetupServices } from '../src/setup.ts';
import { parse } from 'yaml';

// Existing users and confirmed Clerk identities: the stale-token guard passes without erasing.
const handleSetupRequest = (request: Request, env: object, database: Pick<SetupDatabase, 'query'> & Partial<SetupDatabase>,
  services: SetupServices = { getClerkUser: async () => ({ status: 'success' }) }) =>
  handleSetup(request, { CLERK_SECRET_KEY: 'sk_test', ...env } as SetupConfiguration, {
    transaction: async () => { throw new Error('unexpected erasure'); }, ...database,
  }, services);


const execute = promisify(execFile);
const issuer = 'https://clerk.test';
const signingKeys = await generateKeyPair('RS256', { extractable: true });
const environment = {
  CLERK_ISSUER: issuer,
  CLERK_JWT_KEY: await exportSPKI(signingKeys.publicKey),
  CLERK_AUTHORIZED_PARTIES: 'https://oneset.test',
  CATALOG_PUBLISH_TOKEN: 'e2e-publisher-secret',
  ACCESS_TEAM_DOMAIN: issuer,
  ACCESS_AUDIENCE: 'dashboard-e2e-audience',
  ACCESS_APPROVED_EMAIL: 'founder@example.test',
};
async function token(subject: string): Promise<string> {
  return new SignJWT({ sid: `e2e-session-${subject}` })
    .setProtectedHeader({ alg: 'RS256', typ: 'JWT' }).setSubject(subject)
    .setIssuer(issuer).setIssuedAt().setNotBefore('0s').setExpirationTime('1m')
    .sign(signingKeys.privateKey);
}
const engine = new PGlite();
const database: CatalogDatabase = {
  query: async (sql, params = []) => (await engine.query<Record<string, unknown>>(sql, params)).rows,
  transaction: async (sql, params = []) => engine.transaction(async transaction =>
    (await transaction.query<Record<string, unknown>>(sql, params)).rows),
};

const schema = await readFile('../docs/database/migrations/001_documented_schema.sql', 'utf8');
await engine.exec('BEGIN;\n' + schema.slice(schema.indexOf('CREATE TYPE')));
await engine.exec(await readFile('../docs/database/migrations/002_completed_setup.sql', 'utf8'));
await engine.exec(`
  INSERT INTO workout_programs (id, name) VALUES
    (1, 'Full Body'), (2, 'Upper / Lower'), (3, 'Push / Pull / Legs'),
    (4, 'Bro Split'), (5, 'Minimalist Full Body'), (6, 'V-Taper'),
    (7, 'Powerhouse'), (8, 'Classic Physique'),
    (9, 'Free-Weight Full Body'), (10, 'Machine Full Body');
  INSERT INTO users (id, clerk_user_id, preferred_unit, training_days) VALUES (1, 'e2e-follower', 'kg', 3);
  INSERT INTO user_programs (id, user_id, workout_program_id, started_at)
    VALUES ('11111111-1111-4111-8111-111111111111', 1, 10, now());
  UPDATE users SET active_user_program_id = '11111111-1111-4111-8111-111111111111' WHERE id = 1;
  SELECT setval(pg_get_serial_sequence('workout_programs', 'id'), 10);
  SELECT setval(pg_get_serial_sequence('users', 'id'), 1);
`);
await engine.exec(await readFile('../docs/database/migrations/003_catalog_publication.sql', 'utf8'));
await engine.exec(await readFile('../docs/database/migrations/011_catalog_repository_sync.sql', 'utf8'));
await engine.exec(await readFile('../docs/database/migrations/004_offered_program_onboarding.sql', 'utf8'));
for (const migration of [
  '005_cycle_workout_boundaries', '006_completed_session_write', '007_completed_session_day_history',
  '012_cycle_workout_integrity', '013_alternating_training_weeks', '014_catalog_exercise_deletion',
]) {
  await engine.exec(await readFile(`../docs/database/migrations/${migration}.sql`, 'utf8'));
}

after(async () => { await engine.close(); });

test('founder preview and publish command persists the YAML catalog for authenticated app reads', async () => {
  const server = createServer(async (incoming, outgoing) => {
    try {
      const chunks: Buffer[] = [];
      for await (const chunk of incoming) chunks.push(Buffer.from(chunk));
      const payload = Buffer.concat(chunks);
      const request = new Request(`http://127.0.0.1${incoming.url ?? '/'}`, {
        method: incoming.method,
        headers: new Headers(incoming.headers as HeadersInit),
        ...(payload.length === 0 ? {} : { body: payload }),
      });
      const response = await handleCatalogRequest(request, environment, database);
      outgoing.writeHead(response.status, Object.fromEntries(response.headers.entries()));
      outgoing.end(await response.text());
    } catch {
      outgoing.writeHead(500);
      outgoing.end();
    }
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const address = server.address();
  assert.ok(address && typeof address === 'object');
  const reviewDirectory = await mkdtemp(join(tmpdir(), 'oneset-catalog-e2e-'));
  const reviewFile = join(reviewDirectory, 'review.json');
  const sourceDirectory = join(reviewDirectory, 'catalog');
  await cp('catalog', sourceDirectory, { recursive: true });
  await writeFile(join(sourceDirectory, 'programs', 'z-founder-authored-plan.yaml'), `key: founder-authored-plan
name: Founder Authored Plan
recommended_weeks: 6
format: A / B / C
emphasis: A new plan added without an app or Worker configuration change.
workouts:
  - key: founder-authored-plan-a
    name: Workout A
    position: 1
    exercises:
      - key: founder-authored-plan-a-hack-squat
        exercise: hack-squat-machine
        position: 1
        reps: { minimum: 8, maximum: 12 }
        scope: reps
`);
  const cliEnvironment = {
    ...process.env,
    ONESET_CATALOG_API_E2E: `http://127.0.0.1:${address.port}`,
    ONESET_CATALOG_PUBLISH_TOKEN_E2E: environment.CATALOG_PUBLISH_TOKEN,
  };

  try {
    const preview = await execute(process.execPath, [
      '--import', 'tsx', 'scripts/catalog.ts', 'preview', '--environment', 'e2e',
      '--source', sourceDirectory, '--preview-file', reviewFile,
    ], { cwd: process.cwd(), env: cliEnvironment });
    assert.match(preview.stdout, /Preview for e2e/);
    assert.match(preview.stdout, /Machine Full Body/);

    const publication = await execute(process.execPath, [
      '--import', 'tsx', 'scripts/catalog.ts', 'publish', '--environment', 'e2e',
      '--source', sourceDirectory, '--preview-file', reviewFile,
    ], { cwd: process.cwd(), env: cliEnvironment });
    assert.match(publication.stdout, /Published catalog to e2e:/);

    const followerToken = await new SignJWT({ sid: 'e2e-session' })
      .setProtectedHeader({ alg: 'RS256', typ: 'JWT' }).setSubject('e2e-follower')
      .setIssuer(issuer).setIssuedAt().setNotBefore('0s').setExpirationTime('1m')
      .sign(signingKeys.privateKey);
    const response = await fetch(`http://127.0.0.1:${address.port}/v1/catalog`, {
      headers: { Authorization: `Bearer ${followerToken}`, 'X-OneSet-Alternating-Weeks': '1' },
    });
    assert.equal(response.status, 200);
    const result = await response.json() as {
      catalog: {
        programs: Array<{ key: string; recommended_weeks: number; training_days_per_week: number;
          workouts: Array<{ key: string }> }>;
        exercises: Array<{ key: string; instructions: string; stopping_guidance: string; warmup_guidance: string }>;
      };
    };
    const sourceExercises = parse(await readFile(join(sourceDirectory, 'exercises.yaml'), 'utf8')) as { exercises: unknown[] };
    const sourcePrograms = (await readdir(join(sourceDirectory, 'programs')))
      .filter(file => file.endsWith('.yaml')).sort();
    const expectedCatalog = {
      exercises: sourceExercises.exercises,
      programs: await Promise.all(sourcePrograms.map(async file => {
        const program = parse(await readFile(join(sourceDirectory, 'programs', file), 'utf8')) as {
          workouts: Array<{ week_parity?: 'odd' | 'even'; removed?: boolean; exercises: Array<{ removed?: boolean; position: number }> }>;
        };
        const workouts = program.workouts.filter(workout => !workout.removed).map(workout => ({
          ...workout, exercises: workout.exercises.filter(slot => !slot.removed)
            .sort((first, second) => first.position - second.position),
        }));
        return { ...program, workouts, training_days_per_week: workouts.filter(workout => workout.week_parity !== 'even').length };
      })),
    };
    assert.deepEqual(result.catalog, expectedCatalog);
    assert.equal(result.catalog.programs.length, 13);
    const machineProgram = result.catalog.programs.find(program => program.key === 'machine-full-body');
    assert.equal(machineProgram?.recommended_weeks, 8);
    assert.equal(machineProgram?.workouts.length, 3);
    assert.equal(result.catalog.exercises.length, 436);
    const hackSquat = result.catalog.exercises.find(exercise => exercise.key === 'hack-squat-machine');
    assert.equal(typeof hackSquat?.instructions, 'string');
    assert.equal(typeof hackSquat?.stopping_guidance, 'string');
    assert.equal(typeof hackSquat?.warmup_guidance, 'string');
    assert.equal(result.catalog.programs.some(program => program.key === 'founder-authored-plan'), true);

    const rotation = result.catalog.programs.find(program => program.key === 'hit-upper-lower-rotation');
    assert.equal(rotation?.training_days_per_week, 2);
    assert.equal(rotation?.workouts.length, 4);
    const legacyResponse = await fetch(`http://127.0.0.1:${address.port}/v1/catalog`, {
      headers: { Authorization: `Bearer ${followerToken}`, 'If-None-Match': response.headers.get('ETag')! },
    });
    assert.equal(legacyResponse.status, 200);
    assert.notEqual(legacyResponse.headers.get('ETag'), response.headers.get('ETag'));
    const legacy = await legacyResponse.json() as typeof result;
    assert.equal(legacy.catalog.programs.some(program => program.key === rotation?.key), false);

    const newUserToken = await new SignJWT({ sid: 'e2e-new-user-session' })
      .setProtectedHeader({ alg: 'RS256', typ: 'JWT' }).setSubject('e2e-new-user')
      .setIssuer(issuer).setIssuedAt().setNotBefore('0s').setExpirationTime('1m')
      .sign(signingKeys.privateKey);
    const newSetup = {
      preferred_unit: 'kg', training_days: 3, program_id: 'founder-authored-plan',
      cycle_id: '22222222-2222-4222-8222-222222222222',
    };
    const setupDatabase = { query: database.query };
    const saved = await handleSetupRequest(new Request('https://api.oneset.test/v1/me/setup', {
      method: 'PUT',
      headers: { Authorization: `Bearer ${newUserToken}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(newSetup),
    }), environment, setupDatabase);
    assert.equal(saved.status, 200, JSON.stringify(await saved.clone().json()));
    assert.deepEqual(await saved.json(), { setup: newSetup });
    const restored = await handleSetupRequest(new Request('https://api.oneset.test/v1/me/setup', {
      headers: { Authorization: `Bearer ${newUserToken}` },
    }), environment, setupDatabase);
    assert.deepEqual(await restored.json(), { setup: newSetup });

    const rotationCycle = crypto.randomUUID();
    await database.query(`INSERT INTO user_programs (id, user_id, workout_program_id, started_at)
      SELECT $1::uuid, owner.id, program.id, now() FROM users AS owner
      CROSS JOIN workout_programs AS program
      WHERE owner.clerk_user_id = 'e2e-new-user' AND program.authoring_key = 'hit-upper-lower-rotation'`, [rotationCycle]);
    const required = async (week: number) => (await database.query(`SELECT workout.authoring_key
      FROM required_workouts_for_cycle_week($1::uuid, $2::integer) AS required
      JOIN workouts AS workout ON workout.id = required.workout_id ORDER BY required.workout_position`,
    [rotationCycle, String(week)])).map(row => row.authoring_key);
    const rotationKey = 'hit-upper-lower-rotation';
    const odd = ['chest-back', 'legs'].map(suffix => `${rotationKey}-${suffix}`);
    const even = ['delts-arms', 'legs-advanced'].map(suffix => `${rotationKey}-${suffix}`);
    assert.deepEqual(await required(1), odd);
    assert.deepEqual(await required(2), even);
    const authored = expectedCatalog.programs.find(program => 'key' in program && program.key === rotationKey);
    assert.ok(authored);
    const rotationSource = authored as unknown as { workouts: Array<{
      key: string; name: string; exercises: Array<{ key: string; exercise: string }>;
    }> };
    const finish = async (workoutKey: string, week: number, day: number) => {
      const workout = rotationSource.workouts.find(item => item.key === workoutKey)!;
      const slot = workout.exercises[0]!;
      const payload = {
        session_id: crypto.randomUUID(), cycle_id: rotationCycle,
        program_key: rotationKey, workout_key: workoutKey, workout_name: workout.name, week_number: week, day_number: day,
        started_at: '2026-10-01T10:00:00Z', completed_at: '2026-10-01T10:10:00Z',
        sets: [{
          workout_exercise_key: slot.key, exercise_key: slot.exercise, position: 1,
          prescription: {
            name: slot.exercise, instructions: 'Use control.', stopping_guidance: 'Stop when form breaks.',
            warmup_guidance: { steps: [], note: 'Warm up.' }, reps_min: 1, reps_max: 10, rep_scope: 'reps',
          },
          unit: 'kg', weight: 40, reps: 1, completed_at: '2026-10-01T10:05:00Z',
        }],
      };
      const [session] = await database.transaction(
        "SELECT save_completed_session_with_day('e2e-new-user', $1::jsonb) AS status", [JSON.stringify(payload)],
      );
      return session?.status;
    };
    assert.equal(await finish(even[0]!, 1, 1), 'invalid_session');
    for (const [index, workoutKey] of [...odd, ...even].entries()) {
      const week = Math.floor(index / 2) + 1;
      assert.equal(await finish(workoutKey, week, index % 2 + 1), 'created');
      assert.deepEqual(await database.query('SELECT current_training_week FROM user_programs WHERE id = $1', [rotationCycle]),
        [{ current_training_week: Math.floor((index + 1) / 2) + 1 }]);
    }
    assert.deepEqual(await required(3), odd);

    const preserved = await database.query(`SELECT program.id, users.active_user_program_id
      FROM workout_programs program JOIN user_programs cycle ON cycle.workout_program_id = program.id
      JOIN users ON users.id = cycle.user_id WHERE program.authoring_key = 'machine-full-body'`);
    assert.deepEqual(preserved, [{ id: 10, active_user_program_id: '11111111-1111-4111-8111-111111111111' }]);

    await database.query(`INSERT INTO completed_workouts (user_program_id, week_number, workout_id)
      SELECT cycle.id, 2, link.workout_id FROM user_programs cycle
      JOIN workout_programs program ON program.id = cycle.workout_program_id
      JOIN program_workouts link ON link.program_id = program.id
      WHERE cycle.id = $1 LIMIT 1 ON CONFLICT DO NOTHING`, ['11111111-1111-4111-8111-111111111111']);
    const programFile = join(sourceDirectory, 'programs', '10-machine-full-body.yaml');
    const originalProgram = await readFile(programFile, 'utf8');
    await writeFile(programFile, `${originalProgram.trimEnd()}\nremoved: true\n`);

    const removedPreview = await execute(process.execPath, [
      '--import', 'tsx', 'scripts/catalog.ts', 'preview', '--environment', 'e2e',
      '--source', sourceDirectory, '--preview-file', reviewFile,
    ], { cwd: process.cwd(), env: cliEnvironment });
    assert.match(removedPreview.stdout, /remove/i);
    await execute(process.execPath, [
      '--import', 'tsx', 'scripts/catalog.ts', 'publish', '--environment', 'e2e',
      '--source', sourceDirectory, '--preview-file', reviewFile,
    ], { cwd: process.cwd(), env: cliEnvironment });

    const removedCatalog = await fetch(`http://127.0.0.1:${address.port}/v1/catalog`, {
      headers: { Authorization: `Bearer ${followerToken}` },
    });
    const removedResult = await removedCatalog.json() as {
      catalog: { programs: Array<{ key: string; removed?: boolean }> };
    };
    assert.equal(removedResult.catalog.programs.find(program => program.key === 'machine-full-body')?.removed, true);
    const existingFollowerSetup = await handleSetupRequest(new Request('https://api.oneset.test/v1/me/setup', {
      headers: { Authorization: `Bearer ${followerToken}` },
    }), environment, setupDatabase);
    assert.deepEqual(await existingFollowerSetup.json(), { setup: {
      preferred_unit: 'kg', training_days: 3, program_id: 'machine-full-body',
      cycle_id: '11111111-1111-4111-8111-111111111111',
    } });
    const staleExistingUpload = await handleSetupRequest(new Request('https://api.oneset.test/v1/me/setup', {
      method: 'PUT',
      headers: { Authorization: `Bearer ${followerToken}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ ...newSetup, program_id: 'machine-full-body' }),
    }), environment, setupDatabase);
    assert.deepEqual(await staleExistingUpload.json(), { setup: {
      preferred_unit: 'kg', training_days: 3, program_id: 'machine-full-body',
      cycle_id: '11111111-1111-4111-8111-111111111111',
    } });

    const removedSelection = await handleSetupRequest(new Request('https://api.oneset.test/v1/me/setup', {
      method: 'PUT',
      headers: { Authorization: `Bearer ${await token('pending-new-user')}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ ...newSetup, program_id: 'machine-full-body' }),
    }), environment, setupDatabase);
    assert.equal(removedSelection.status, 409);
    assert.deepEqual(await removedSelection.json(), { error: { code: 'PROGRAM_UNAVAILABLE' } });
    const rejectedNewUser = await database.query(`SELECT count(*)::integer AS cycles FROM user_programs
      JOIN users ON users.id = user_programs.user_id WHERE users.clerk_user_id = 'pending-new-user'`);
    assert.deepEqual(rejectedNewUser, [{ cycles: 0 }]);

    await writeFile(programFile, originalProgram);
    await execute(process.execPath, [
      '--import', 'tsx', 'scripts/catalog.ts', 'preview', '--environment', 'e2e',
      '--source', sourceDirectory, '--preview-file', reviewFile,
    ], { cwd: process.cwd(), env: cliEnvironment });
    await execute(process.execPath, [
      '--import', 'tsx', 'scripts/catalog.ts', 'publish', '--environment', 'e2e',
      '--source', sourceDirectory, '--preview-file', reviewFile,
    ], { cwd: process.cwd(), env: cliEnvironment });

    const restoredState = await database.query(`SELECT program.id, program.is_offered,
        users.active_user_program_id, count(DISTINCT completion.workout_id)::integer AS completed_workouts
      FROM workout_programs program
      JOIN user_programs cycle ON cycle.workout_program_id = program.id
      JOIN users ON users.id = cycle.user_id
      LEFT JOIN completed_workouts completion ON completion.user_program_id = cycle.id
      WHERE program.authoring_key = 'machine-full-body'
      GROUP BY program.id, program.is_offered, users.active_user_program_id`);
    assert.deepEqual(restoredState, [{ id: 10, is_offered: true,
      active_user_program_id: '11111111-1111-4111-8111-111111111111', completed_workouts: 1 }]);
    const nowAvailable = await handleSetupRequest(new Request('https://api.oneset.test/v1/me/setup', {
      method: 'PUT',
      headers: { Authorization: `Bearer ${await token('restorable-user')}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ ...newSetup, program_id: 'machine-full-body',
        cycle_id: '33333333-3333-4333-8333-333333333333' }),
    }), environment, setupDatabase);
    assert.equal(nowAvailable.status, 200, JSON.stringify(await nowAvailable.clone().json()));
  } finally {
    server.close();
    await once(server, 'close');
    await rm(reviewDirectory, { recursive: true, force: true });
  }
});

async function publishSource(source: unknown): Promise<{ preview: Response; publication?: Response }> {
  const sourceFingerprint = createHash('sha256').update(JSON.stringify(source)).digest('hex');
  const maintenance = (path: string, body: unknown) => new Request(`https://api.oneset.test${path}`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${environment.CATALOG_PUBLISH_TOKEN}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  const preview = await handleCatalogRequest(maintenance('/v1/maintenance/catalog/preview',
    { source, source_fingerprint: sourceFingerprint }), environment, database);
  if (preview.status !== 200) return { preview };
  const review = await preview.clone().json() as { preview_id: string; backend_fingerprint: string };
  const publication = await handleCatalogRequest(maintenance('/v1/maintenance/catalog/publish',
    { source, source_fingerprint: sourceFingerprint, ...review }), environment, database);
  return { preview, publication };
}

type Source = {
  exercises: Array<Record<string, unknown> & { key: string }>;
  programs: Array<{ removed?: boolean; workouts: Array<{ key: string; removed?: boolean;
    exercises: Array<Record<string, unknown> & { key: string; exercise: string; removed?: boolean }> }> }>;
};

test('publication deletes unused exercises with their removed slots, but never logged history', async () => {
  const [state] = await database.query('SELECT source_document FROM catalog_state WHERE singleton = true');
  const published = state!.source_document as Source;
  const workout = published.programs.find(program => !program.removed)!.workouts.find(item => !item.removed)!;
  const template = published.exercises.find(exercise => exercise.key === workout.exercises[0]!.exercise)!;
  const extra = (key: string) => ({ ...template, key, name: `Deletable ${key}`, video_key: undefined, thumbnail_key: undefined });
  const withExtras = structuredClone(published);
  const extrasWorkout = withExtras.programs.flatMap(program => program.workouts).find(item => item.key === workout.key)!;
  withExtras.exercises.push(
    JSON.parse(JSON.stringify(extra('deletable-unused'))),
    JSON.parse(JSON.stringify(extra('deletable-slotted'))),
    JSON.parse(JSON.stringify(extra('deletable-logged'))),
  );
  for (const key of ['deletable-slotted', 'deletable-logged']) {
    extrasWorkout.exercises.push({ ...extrasWorkout.exercises[0]!, key: `${workout.key}-${key}`, exercise: key,
      removed: true, supersets: undefined });
  }
  const added = await publishSource(JSON.parse(JSON.stringify(withExtras)));
  assert.equal(added.publication?.status, 200, JSON.stringify(await (added.publication ?? added.preview).clone().json()));

  // An active slot cannot lose its exercise.
  const activeReference = structuredClone(withExtras);
  activeReference.programs.flatMap(program => program.workouts).find(item => item.key === workout.key)!
    .exercises.find(slot => slot.key === `${workout.key}-deletable-slotted`)!.removed = false;
  activeReference.exercises = activeReference.exercises.filter(exercise => exercise.key !== 'deletable-slotted');
  const rejected = await publishSource(activeReference);
  assert.equal(rejected.preview.status, 422);

  // Logged sets keep their exercise and slot.
  const [ids] = await database.query(`SELECT slot.id AS slot_id, exercise.id AS exercise_id, membership.workout_id
    FROM workout_exercises slot JOIN exercises exercise ON exercise.id = slot.exercise_id
    JOIN program_workouts membership ON membership.workout_id = slot.workout_id
    WHERE slot.authoring_key = $1 LIMIT 1`, [`${workout.key}-deletable-logged`]);
  await engine.query(`INSERT INTO workout_sessions (id, user_program_id, workout_id, week_number, workout_name, started_at)
    VALUES ('44444444-4444-4444-8444-444444444444', '11111111-1111-4111-8111-111111111111', $1, 1, 'Logged', now())`,
  [ids!.workout_id]);
  await engine.query(`INSERT INTO workout_session_sets (workout_session_id, position, workout_exercise_id, exercise_id,
      prescription, unit) VALUES ('44444444-4444-4444-8444-444444444444', 1, $1, $2, '{}', 'kg')`,
  [ids!.slot_id, ids!.exercise_id]);
  const withoutLogged = structuredClone(withExtras);
  withoutLogged.exercises = withoutLogged.exercises.filter(exercise => exercise.key !== 'deletable-logged');
  for (const program of withoutLogged.programs) for (const item of program.workouts) {
    item.exercises = item.exercises.filter(slot => slot.exercise !== 'deletable-logged');
  }
  const blocked = await publishSource(withoutLogged);
  assert.equal(blocked.publication?.status, 422);
  assert.deepEqual(await database.query(`SELECT count(*)::integer AS count FROM exercises
    WHERE authoring_key = 'deletable-logged'`), [{ count: 1 }]);
  await engine.query(`DELETE FROM workout_sessions WHERE id = '44444444-4444-4444-8444-444444444444'`);

  const deleted = await publishSource(JSON.parse(JSON.stringify(published)));
  assert.equal(deleted.publication?.status, 200, JSON.stringify(await deleted.preview.clone().json()));
  const kinds = (await deleted.preview.json() as { changes: Array<{ kind: string }> }).changes.map(change => change.kind);
  assert.equal(kinds.filter(kind => kind === 'delete shared exercise').length, 3);
  assert.equal(kinds.filter(kind => kind === 'delete exercise slot').length, 2);
  assert.deepEqual(await database.query(`SELECT
      (SELECT count(*)::integer FROM exercises WHERE authoring_key LIKE 'deletable-%') AS exercises,
      (SELECT count(*)::integer FROM workout_exercises WHERE authoring_key LIKE '%-deletable-%') AS slots`),
  [{ exercises: 0, slots: 0 }]);
});

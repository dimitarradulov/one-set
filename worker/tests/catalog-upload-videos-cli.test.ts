import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { mkdtemp, mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { parse } from 'yaml';
import { validateCatalogSource } from '../src/catalog-validation.js';
import {
  exerciseVideoEncodeArguments,
  setExerciseVideo,
  uploadExerciseThumbnails,
  uploadExerciseVideos,
  wranglerVideoUploader,
  type ExerciseVideoUploader,
} from '../scripts/exercise-videos.js';

const exercisesYAML = `exercises:
  - key: machine-chest-press
    name: Machine Chest Press
    default_reps:
      maximum: 10
      minimum: 6
    instructions: Use the machine's full controlled range of motion, pause briefly in the stretched position, and
      press without bouncing.
    rest_seconds: 180
    warmup_guidance: Prepare with lighter sets as needed before the working set.
    stopping_guidance: Stop when another full repetition cannot be completed with controlled technique.
  - key: seated-cable-row
    name: Seated Cable Row
    default_reps: { minimum: 8, maximum: 12 }
    instructions: Pull the handle to your torso and return under control.
    rest_seconds: 150
    warmup_guidance: Prepare with lighter sets as needed before the working set.
    stopping_guidance: Stop when another full repetition cannot be completed with controlled technique.
  - key: pec-deck
    name: Pec Deck
    default_reps: { minimum: 8, maximum: 12 }
    instructions: Bring the handles together in front of your chest.
    rest_seconds: 120
    warmup_guidance: Prepare with lighter sets as needed before the working set.
    stopping_guidance: Stop when another full repetition cannot be completed with controlled technique.
`;

const programYAML = `key: machine-full-body
name: Machine Full Body
recommended_weeks: 8
format: A / B / C
emphasis: Maximum stability, simple progression, and a low-skill environment for high effort.
workouts:
  - key: machine-full-body-a
    name: Workout A
    position: 1
    exercises:
      - key: machine-full-body-a-chest-press
        exercise: machine-chest-press
        position: 1
        reps: { minimum: 6, maximum: 10 }
`;

// SHA-256 of the literal fixture contents, computed independently with `shasum -a 256`.
const chestPressHash = 'ecdb2a721d9b289b0eeb8726d8b43d6827cd0de8b70092b7c33f80ca1cbacf36';

interface Fixture {
  root: string;
  source: string;
  videos: string;
  exercisesPath: string;
}

async function makeFixture(videos: Record<string, string>): Promise<Fixture> {
  const root = await mkdtemp(join(tmpdir(), 'oneset-upload-videos-'));
  const source = join(root, 'catalog');
  const videoDirectory = join(root, 'videos');
  await mkdir(join(source, 'programs'), { recursive: true });
  await mkdir(videoDirectory);
  const exercisesPath = join(source, 'exercises.yaml');
  await writeFile(exercisesPath, exercisesYAML);
  await writeFile(join(source, 'programs', 'machine-full-body.yaml'), programYAML);
  for (const [name, contents] of Object.entries(videos)) await writeFile(join(videoDirectory, name), contents);
  return { root, source, videos: videoDirectory, exercisesPath };
}

class FakeUploader implements ExerciseVideoUploader {
  readonly objects = new Map<string, { bytes: Buffer; contentType: string; cacheControl: string }>();
  readonly calls: string[] = [];

  async exists(key: string): Promise<boolean> {
    this.calls.push(`exists ${key}`);
    return this.objects.has(key);
  }

  async put(key: string, file: string, metadata: { contentType: string; cacheControl: string }): Promise<void> {
    this.calls.push(`put ${key}`);
    this.objects.set(key, { bytes: await readFile(file), ...metadata });
  }

  get puts(): string[] {
    return this.calls.filter(call => call.startsWith('put '));
  }
}

async function readExercises(path: string): Promise<Array<Record<string, unknown>>> {
  return (parse(await readFile(path, 'utf8')) as { exercises: Array<Record<string, unknown>> }).exercises;
}

function silent(): (line: string) => void {
  return () => {};
}

test('upload-videos stores each video at its content-addressed key with immutable video metadata', async () => {
  const fixture = await makeFixture({ 'machine-chest-press.mp4': 'chest press video', 'seated-cable-row.mp4': 'row video' });
  const uploader = new FakeUploader();
  try {
    await uploadExerciseVideos({
      source: fixture.source, videos: fixture.videos, dryRun: false, uploader, log: silent(),
    });

    const chestPressKey = `exercise-videos/machine-chest-press/${chestPressHash}.mp4`;
    assert.deepEqual([...uploader.objects.keys()].sort(), [
      chestPressKey,
      'exercise-videos/seated-cable-row/022445b4e8368db71cee06f2f56b1fddbd0aa394b256dcedd487c1feb4494f2c.mp4',
    ].sort());
    const object = uploader.objects.get(chestPressKey);
    assert.equal(object?.bytes.toString('utf8'), 'chest press video');
    assert.equal(object?.contentType, 'video/mp4');
    assert.equal(object?.cacheControl, 'public, max-age=31536000, immutable');
  } finally {
    await rm(fixture.root, { recursive: true, force: true });
  }
});

test('upload-videos writes video_key into the catalog source without reformatting other lines', async () => {
  const fixture = await makeFixture({ 'machine-chest-press.mp4': 'chest press video', 'seated-cable-row.mp4': 'row video' });
  try {
    const result = await uploadExerciseVideos({
      source: fixture.source, videos: fixture.videos, dryRun: false, uploader: new FakeUploader(), log: silent(),
    });

    const text = await readFile(fixture.exercisesPath, 'utf8');
    const exercises = await readExercises(fixture.exercisesPath);
    assert.equal(exercises[0].video_key, `exercise-videos/machine-chest-press/${chestPressHash}.mp4`);
    assert.equal(exercises[1].video_key,
      'exercise-videos/seated-cable-row/022445b4e8368db71cee06f2f56b1fddbd0aa394b256dcedd487c1feb4494f2c.mp4');
    assert.equal(exercises[2].video_key, undefined);
    assert.equal(text.split('\n').filter(line => !line.startsWith('    video_key: ')).join('\n'), exercisesYAML);
    assert.match(text, /press without bouncing\.\n    rest_seconds: 180\n/);
    assert.match(text, /controlled technique\.\n    video_key: exercise-videos\/machine-chest-press\//);
    assert.equal(result.keyChanges.length, 2);

    const program = parse(programYAML);
    assert.deepEqual(validateCatalogSource({ exercises, programs: [program] }).errors, []);
  } finally {
    await rm(fixture.root, { recursive: true, force: true });
  }
});

test('a second upload-videos run uploads nothing and changes nothing', async () => {
  const fixture = await makeFixture({ 'machine-chest-press.mp4': 'chest press video', 'seated-cable-row.mp4': 'row video' });
  const uploader = new FakeUploader();
  try {
    await uploadExerciseVideos({ source: fixture.source, videos: fixture.videos, dryRun: false, uploader, log: silent() });
    const afterFirstRun = await readFile(fixture.exercisesPath, 'utf8');
    const putsAfterFirstRun = uploader.puts.length;

    const second = await uploadExerciseVideos({
      source: fixture.source, videos: fixture.videos, dryRun: false, uploader, log: silent(),
    });

    assert.equal(uploader.puts.length, putsAfterFirstRun);
    assert.deepEqual(second.uploaded, []);
    assert.deepEqual(second.keyChanges, []);
    assert.equal(await readFile(fixture.exercisesPath, 'utf8'), afterFirstRun);
  } finally {
    await rm(fixture.root, { recursive: true, force: true });
  }
});

test('upload-videos leaves objects that already exist untouched and still links them', async () => {
  const fixture = await makeFixture({ 'machine-chest-press.mp4': 'chest press video', 'seated-cable-row.mp4': 'row video' });
  const uploader = new FakeUploader();
  const chestPressKey = `exercise-videos/machine-chest-press/${chestPressHash}.mp4`;
  uploader.objects.set(chestPressKey, {
    bytes: Buffer.from('previously uploaded'), contentType: 'video/mp4', cacheControl: 'public, max-age=31536000, immutable',
  });
  try {
    const result = await uploadExerciseVideos({
      source: fixture.source, videos: fixture.videos, dryRun: false, uploader, log: silent(),
    });

    assert.deepEqual(uploader.puts, [
      'put exercise-videos/seated-cable-row/022445b4e8368db71cee06f2f56b1fddbd0aa394b256dcedd487c1feb4494f2c.mp4',
    ]);
    assert.equal(uploader.objects.get(chestPressKey)?.bytes.toString('utf8'), 'previously uploaded');
    assert.deepEqual(result.skipped, [chestPressKey]);
    assert.equal((await readExercises(fixture.exercisesPath))[0].video_key, chestPressKey);
  } finally {
    await rm(fixture.root, { recursive: true, force: true });
  }
});

test('upload-videos refuses unknown file names before touching storage or the catalog', async () => {
  const fixture = await makeFixture({
    'machine-chest-press.mp4': 'chest press video',
    'chest-press-machine.mp4': 'misnamed video',
    'seated-cable-row.mov': 'wrong extension',
    '.DS_Store': 'finder metadata',
  });
  const uploader = new FakeUploader();
  try {
    await assert.rejects(
      uploadExerciseVideos({ source: fixture.source, videos: fixture.videos, dryRun: false, uploader, log: silent() }),
      (error: Error) => {
        assert.match(error.message, /Refusing to upload/);
        assert.match(error.message, /- chest-press-machine\.mp4/);
        assert.match(error.message, /- seated-cable-row\.mov/);
        assert.doesNotMatch(error.message, /DS_Store|- machine-chest-press\.mp4/);
        return true;
      },
    );
    assert.deepEqual(uploader.calls, []);
    assert.equal(await readFile(fixture.exercisesPath, 'utf8'), exercisesYAML);
  } finally {
    await rm(fixture.root, { recursive: true, force: true });
  }
});

test('an upload-videos dry run reports planned uploads and key changes without changing anything', async () => {
  const fixture = await makeFixture({ 'machine-chest-press.mp4': 'chest press video', 'seated-cable-row.mp4': 'row video' });
  const uploader = new FakeUploader();
  const lines: string[] = [];
  try {
    const result = await uploadExerciseVideos({
      source: fixture.source, videos: fixture.videos, dryRun: true, uploader, log: line => lines.push(line),
    });

    assert.deepEqual(uploader.puts, []);
    assert.equal(uploader.objects.size, 0);
    assert.equal(await readFile(fixture.exercisesPath, 'utf8'), exercisesYAML);
    assert.equal(result.uploaded.length, 2);
    const output = lines.join('\n');
    assert.match(output, /Would upload 2 of 2/);
    assert.match(output, new RegExp(`upload: exercise-videos/machine-chest-press/${chestPressHash}\\.mp4`));
    assert.match(output, new RegExp(`set: machine-chest-press exercise-videos/machine-chest-press/${chestPressHash}\\.mp4`));
    assert.match(output, /Dry run: nothing was uploaded/);
  } finally {
    await rm(fixture.root, { recursive: true, force: true });
  }
});

test('re-encoding one video replaces only that exercise video_key and keeps the old object', async () => {
  const fixture = await makeFixture({ 'machine-chest-press.mp4': 'chest press video', 'seated-cable-row.mp4': 'row video' });
  const uploader = new FakeUploader();
  try {
    await uploadExerciseVideos({ source: fixture.source, videos: fixture.videos, dryRun: false, uploader, log: silent() });
    const rowKey = (await readExercises(fixture.exercisesPath))[1].video_key;
    await writeFile(join(fixture.videos, 'machine-chest-press.mp4'), 'chest press video, re-encoded');

    const result = await uploadExerciseVideos({
      source: fixture.source, videos: fixture.videos, dryRun: false, uploader, log: silent(),
    });

    const newKey = 'exercise-videos/machine-chest-press/986ed10f6bd045d7d2e594b43606aeaf64db0cb3780b8d12404356352d9bcce3.mp4';
    assert.deepEqual(result.uploaded, [newKey]);
    assert.deepEqual(result.keyChanges, [{
      exercise: 'machine-chest-press', from: `exercise-videos/machine-chest-press/${chestPressHash}.mp4`, to: newKey,
    }]);
    const exercises = await readExercises(fixture.exercisesPath);
    assert.equal(exercises[0].video_key, newKey);
    assert.equal(exercises[1].video_key, rowKey);
    assert.equal((await readFile(fixture.exercisesPath, 'utf8')).match(/video_key:/g)?.length, 2);
    assert.ok(uploader.objects.has(`exercise-videos/machine-chest-press/${chestPressHash}.mp4`));
  } finally {
    await rm(fixture.root, { recursive: true, force: true });
  }
});

test('the Wrangler uploader checks and puts remote objects in the oneset-videos bucket', async () => {
  const commands: string[][] = [];
  const key = `exercise-videos/machine-chest-press/${chestPressHash}.mp4`;
  const responses = [
    { exitCode: 0, output: '' },
    { exitCode: 1, output: '✘ [ERROR] The specified key does not exist.\n' },
    { exitCode: 0, output: 'Upload complete.\n' },
  ];
  const uploader = wranglerVideoUploader({
    run: async args => {
      commands.push(args);
      return responses.shift()!;
    },
  });

  assert.equal(await uploader.exists(key), true);
  assert.equal(await uploader.exists(key), false);
  await uploader.put(key, '/videos/machine-chest-press.mp4', {
    contentType: 'video/mp4', cacheControl: 'public, max-age=31536000, immutable',
  });

  assert.deepEqual(commands, [
    ['r2', 'object', 'get', `oneset-videos/${key}`, '--remote', '--pipe'],
    ['r2', 'object', 'get', `oneset-videos/${key}`, '--remote', '--pipe'],
    ['r2', 'object', 'put', `oneset-videos/${key}`, '--remote', '--file', '/videos/machine-chest-press.mp4',
      '--content-type', 'video/mp4', '--cache-control', 'public, max-age=31536000, immutable'],
  ]);
});

test('the Wrangler uploader stops on errors other than a missing object', async () => {
  const uploader = wranglerVideoUploader({
    run: async () => ({ exitCode: 1, output: '✘ [ERROR] Authentication error [code: 10000]\n' }),
  });
  const key = `exercise-videos/machine-chest-press/${chestPressHash}.mp4`;

  await assert.rejects(uploader.exists(key), /Could not check oneset-videos\/.*Authentication error/s);
  await assert.rejects(uploader.put(key, '/videos/machine-chest-press.mp4', {
    contentType: 'video/mp4', cacheControl: 'public, max-age=31536000, immutable',
  }), /Could not upload oneset-videos\/.*Authentication error/s);
});

test('the Wrangler uploader retries a transient Cloudflare error before giving up', async () => {
  const key = `exercise-thumbnails/machine-chest-press/${chestPressHash}.jpg`;
  const metadata = { contentType: 'image/jpeg', cacheControl: 'public, max-age=31536000, immutable' };
  const badGateway = { exitCode: 1, output: '✘ [ERROR] Failed to fetch /objects - 502: Bad Gateway;\n' };
  let calls = 0;
  const recovering = wranglerVideoUploader({
    run: async () => (++calls < 3 ? badGateway : { exitCode: 0, output: 'Upload complete.\n' }),
  });
  await recovering.put(key, '/thumbnails/machine-chest-press.jpg', metadata);
  assert.equal(calls, 3);

  calls = 0;
  const failing = wranglerVideoUploader({ run: async () => { calls++; return badGateway; } });
  await assert.rejects(failing.put(key, '/thumbnails/machine-chest-press.jpg', metadata), /502: Bad Gateway/);
  assert.equal(calls, 3);
});

test('the catalog CLI upload-videos command exits with the refusal before running Wrangler', async () => {
  const fixture = await makeFixture({ 'chest-press-machine.mp4': 'misnamed video' });
  try {
    await assert.rejects(promisify(execFile)(process.execPath, [
      '--import', 'tsx', 'scripts/catalog.ts', 'upload-videos',
      '--source', fixture.source, '--videos', fixture.videos, '--dry-run',
    ], { cwd: process.cwd() }), (error: { code?: number; stderr?: string }) => {
      assert.equal(error.code, 1);
      assert.match(error.stderr ?? '', /Refusing to upload: 1 file\(s\)/);
      assert.match(error.stderr ?? '', /- chest-press-machine\.mp4/);
      return true;
    });
    assert.equal(await readFile(fixture.exercisesPath, 'utf8'), exercisesYAML);
  } finally {
    await rm(fixture.root, { recursive: true, force: true });
  }
});

test('set-video uploads a clip with any file name to the chosen exercise and links it', async () => {
  const fixture = await makeFixture({});
  const clip = join(fixture.root, 'machine-neutral-grip-row.mp4');
  await writeFile(clip, 'chest press video');
  const uploader = new FakeUploader();
  try {
    await setExerciseVideo({
      source: fixture.source, exercise: 'machine-chest-press', file: clip, encode: false, uploader, log: silent(),
    });

    const key = `exercise-videos/machine-chest-press/${chestPressHash}.mp4`;
    assert.deepEqual(uploader.puts, [`put ${key}`]);
    const exercises = await readExercises(fixture.exercisesPath);
    assert.equal(exercises[0].video_key, key);
    assert.equal(exercises[1].video_key, undefined);
    assert.equal(await readFile(clip, 'utf8'), 'chest press video');
  } finally {
    await rm(fixture.root, { recursive: true, force: true });
  }
});

test('set-video with encoding uploads the encoder output, not the master', async () => {
  const fixture = await makeFixture({});
  const master = join(fixture.root, 'master.mp4');
  await writeFile(master, 'large master');
  const uploader = new FakeUploader();
  const encoded: string[] = [];
  try {
    await setExerciseVideo({
      source: fixture.source, exercise: 'machine-chest-press', file: master, encode: true, uploader, log: silent(),
      encoder: async (input, output) => {
        encoded.push(input);
        await writeFile(output, 'chest press video');
      },
    });

    assert.deepEqual(encoded, [master]);
    const object = uploader.objects.get(`exercise-videos/machine-chest-press/${chestPressHash}.mp4`);
    assert.equal(object?.bytes.toString('utf8'), 'chest press video');
  } finally {
    await rm(fixture.root, { recursive: true, force: true });
  }
});

test('set-video refuses an unknown exercise key before encoding or uploading', async () => {
  const fixture = await makeFixture({});
  const clip = join(fixture.root, 'clip.mp4');
  await writeFile(clip, 'video');
  const uploader = new FakeUploader();
  try {
    await assert.rejects(setExerciseVideo({
      source: fixture.source, exercise: 'chest-press-machine', file: clip, encode: true, uploader, log: silent(),
      encoder: async () => assert.fail('encoder must not run'),
    }), /Unknown exercise key "chest-press-machine"/);
    assert.deepEqual(uploader.calls, []);
    assert.equal(await readFile(fixture.exercisesPath, 'utf8'), exercisesYAML);
  } finally {
    await rm(fixture.root, { recursive: true, force: true });
  }
});

test('exercise videos are encoded at 720p H.264 CRF 26 without audio and with a front index', () => {
  const args = exerciseVideoEncodeArguments('in.mp4', 'out.mp4');
  assert.deepEqual(args.slice(args.indexOf('-i'), args.indexOf('-i') + 2), ['-i', 'in.mp4']);
  for (const [flag, value] of [['-vf', 'scale=-2:720'], ['-c:v', 'libx264'], ['-crf', '26'], ['-movflags', '+faststart']]) {
    assert.equal(args[args.indexOf(flag) + 1], value);
  }
  assert.ok(args.includes('-an'));
  assert.equal(args.at(-1), 'out.mp4');
});

test('the catalog CLI set-video command with --publish stops on missing credentials before uploading', async () => {
  const fixture = await makeFixture({});
  const clip = join(fixture.root, 'clip.mp4');
  await writeFile(clip, 'video');
  try {
    await assert.rejects(promisify(execFile)(process.execPath, [
      '--import', 'tsx', 'scripts/catalog.ts', 'set-video', '--source', fixture.source,
      '--exercise', 'machine-chest-press', '--file', clip, '--publish', 'development',
    ], {
      cwd: process.cwd(),
      env: { ...process.env, ONESET_CATALOG_API_DEVELOPMENT: '', ONESET_CATALOG_PUBLISH_TOKEN_DEVELOPMENT: '' },
    }), (error: { code?: number; stderr?: string }) => {
      assert.equal(error.code, 1);
      assert.match(error.stderr ?? '', /Set ONESET_CATALOG_API_DEVELOPMENT and its publisher token/);
      return true;
    });
    assert.equal(await readFile(fixture.exercisesPath, 'utf8'), exercisesYAML);
  } finally {
    await rm(fixture.root, { recursive: true, force: true });
  }
});

test('upload-thumbnails stores JPEGs at content-addressed thumbnail keys and writes thumbnail_key', async () => {
  const fixture = await makeFixture({});
  const thumbnails = join(fixture.root, 'thumbnails');
  await mkdir(thumbnails);
  await writeFile(join(thumbnails, 'machine-chest-press.jpg'), 'chest press video');
  const uploader = new FakeUploader();
  try {
    const result = await uploadExerciseThumbnails({
      source: fixture.source, thumbnails, dryRun: false, uploader, log: silent(),
    });

    const key = `exercise-thumbnails/machine-chest-press/${chestPressHash}.jpg`;
    assert.deepEqual(uploader.puts, [`put ${key}`]);
    assert.equal(uploader.objects.get(key)?.contentType, 'image/jpeg');
    assert.equal(uploader.objects.get(key)?.cacheControl, 'public, max-age=31536000, immutable');
    assert.deepEqual(result.keyChanges, [{ exercise: 'machine-chest-press', to: key }]);
    const text = await readFile(fixture.exercisesPath, 'utf8');
    assert.equal(text.split('\n').filter(line => !line.startsWith('    thumbnail_key: ')).join('\n'), exercisesYAML);
    const exercises = await readExercises(fixture.exercisesPath);
    assert.equal(exercises[0].thumbnail_key, key);
    assert.equal(exercises[0].video_key, undefined);
  } finally {
    await rm(fixture.root, { recursive: true, force: true });
  }
});

test('upload-thumbnails refuses files that are not <exercise-key>.jpg', async () => {
  const fixture = await makeFixture({});
  const thumbnails = join(fixture.root, 'thumbnails');
  await mkdir(thumbnails);
  await writeFile(join(thumbnails, 'machine-chest-press.png'), 'png');
  try {
    await assert.rejects(
      uploadExerciseThumbnails({ source: fixture.source, thumbnails, dryRun: false, uploader: new FakeUploader(), log: silent() }),
      /not named <exercise-key>\.jpg/,
    );
  } finally {
    await rm(fixture.root, { recursive: true, force: true });
  }
});

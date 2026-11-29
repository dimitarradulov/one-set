import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readdir, readFile, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { isDeepStrictEqual } from 'node:util';
import { validateCatalogSource, type JsonObject } from '../src/catalog-validation.js';
import { isObject, parseExercises, readPrograms } from './catalog-source.js';

/** The single public R2 bucket that serves exercise videos (ADR 0003). */
export const exerciseVideoBucket = 'oneset-videos';

export interface ExerciseVideoMetadata {
  contentType: string;
  cacheControl: string;
}

/** Content-addressed objects never change, so every cache may keep them forever (ADR 0003). */
export const exerciseVideoMetadata: ExerciseVideoMetadata = {
  contentType: 'video/mp4',
  cacheControl: 'public, max-age=31536000, immutable',
};

/** R2 access for exercise videos. Production uses remote Wrangler commands; tests use a fake. */
export interface ExerciseVideoUploader {
  exists(key: string): Promise<boolean>;
  put(key: string, file: string, metadata: ExerciseVideoMetadata): Promise<void>;
}

export interface VideoKeyChange {
  exercise: string;
  from?: string;
  to: string;
}

export interface UploadVideosResult {
  uploaded: string[];
  skipped: string[];
  keyChanges: VideoKeyChange[];
}

export interface UploadVideosOptions {
  /** Catalog source directory containing exercises.yaml and programs/. */
  source: string;
  /** Folder of <exercise-key>.mp4 files. */
  videos: string;
  dryRun: boolean;
  uploader: ExerciseVideoUploader;
  log?: (line: string) => void;
}

export function exerciseVideoKey(exerciseKey: string, sha256: string): string {
  return `exercise-videos/${exerciseKey}/${sha256}.mp4`;
}

function validationFailure(errors: string[]): Error {
  return new Error(`Catalog validation failed:\n- ${errors.join('\n- ')}`);
}

function exerciseObjects(exercises: unknown, path: string): JsonObject[] {
  if (!Array.isArray(exercises) || !exercises.every(isObject)) throw new Error(`${path}: expected an exercises list`);
  return exercises;
}

/**
 * Sets `video_key` for the given exercises by editing only the affected lines, so the rest of the
 * authored YAML keeps its wrapping, ordering, and flow mappings. The result is parsed back and must
 * differ from the original only in those `video_key` values.
 */
export function setExerciseVideoKeys(text: string, path: string, videoKeys: Map<string, string>): string {
  const lines = text.split('\n');
  for (const [exerciseKey, videoKey] of videoKeys) {
    const start = lines.findIndex(line => line.replace(/\s+$/, '') === `  - key: ${exerciseKey}`);
    if (start === -1) throw new Error(`${path}: cannot find the "  - key: ${exerciseKey}" line to add its video_key`);
    let end = start + 1;
    while (end < lines.length && !/^ {0,2}\S/.test(lines[end])) end++;
    while (end > start + 1 && lines[end - 1].trim() === '') end--;
    const entry = `    video_key: ${videoKey}`;
    const existing = lines.slice(start + 1, end).findIndex(line => /^ {4}video_key:/.test(line));
    if (existing === -1) {
      lines.splice(end, 0, entry);
      continue;
    }
    const index = start + 1 + existing;
    if (index + 1 < end && /^ {5,}\S/.test(lines[index + 1])) {
      throw new Error(`${path}: exercise ${exerciseKey} has a multi-line video_key; edit it by hand first`);
    }
    lines[index] = entry;
  }
  const updated = lines.join('\n');

  const before = exerciseObjects(parseExercises(text, path), path);
  const after = exerciseObjects(parseExercises(updated, path), path);
  const expected = before.map(exercise => {
    const videoKey = typeof exercise.key === 'string' ? videoKeys.get(exercise.key) : undefined;
    return videoKey === undefined ? exercise : { ...exercise, video_key: videoKey };
  });
  if (!isDeepStrictEqual(after, expected)) {
    throw new Error(`${path}: writing video_key values would change other exercise content; nothing was written`);
  }
  return updated;
}

async function sha256File(path: string): Promise<string> {
  return createHash('sha256').update(await readFile(path)).digest('hex');
}

/**
 * Uploads a folder of `<exercise-key>.mp4` exercise videos to content-addressed R2 keys and links
 * them from the exercise catalog source. Existing objects are never overwritten or deleted.
 */
export async function uploadExerciseVideos(options: UploadVideosOptions): Promise<UploadVideosResult> {
  const log = options.log ?? console.log;
  const exercisesPath = join(options.source, 'exercises.yaml');
  const exercisesText = await readFile(exercisesPath, 'utf8');
  const programs = await readPrograms(options.source);
  const rawExercises = parseExercises(exercisesText, exercisesPath);
  const { errors } = validateCatalogSource({ exercises: rawExercises, programs });
  if (errors.length > 0) throw validationFailure(errors);
  const exercises = new Map(exerciseObjects(rawExercises, exercisesPath)
    .map(exercise => [String(exercise.key), exercise]));

  const entries = (await readdir(options.videos, { withFileTypes: true }))
    .filter(entry => !entry.name.startsWith('.'))
    .sort((left, right) => left.name.localeCompare(right.name));
  const refused: string[] = [];
  const videos: Array<{ exercise: string; file: string }> = [];
  for (const entry of entries) {
    const match = /^(.+)\.mp4$/.exec(entry.name);
    if (!entry.isFile() || !match || !exercises.has(match[1])) {
      refused.push(entry.name);
      continue;
    }
    videos.push({ exercise: match[1], file: join(options.videos, entry.name) });
  }
  if (refused.length > 0) {
    throw new Error([
      `Refusing to upload: ${refused.length} file(s) in ${options.videos} are not named <exercise-key>.mp4 `
        + 'for a catalog exercise. Nothing was uploaded.',
      ...refused.map(name => `- ${name}`),
    ].join('\n'));
  }
  if (videos.length === 0) throw new Error(`No <exercise-key>.mp4 files found in ${options.videos}.`);

  const planned: Array<{ exercise: string; file: string; key: string; exists: boolean }> = [];
  for (const video of videos) {
    const key = exerciseVideoKey(video.exercise, await sha256File(video.file));
    planned.push({ ...video, key, exists: await options.uploader.exists(key) });
  }
  const keyChanges: VideoKeyChange[] = planned
    .filter(video => exercises.get(video.exercise)?.video_key !== video.key)
    .map(video => {
      const from = exercises.get(video.exercise)?.video_key;
      return { exercise: video.exercise, ...(typeof from === 'string' ? { from } : {}), to: video.key };
    });
  const uploads = planned.filter(video => !video.exists);
  const skipped = planned.filter(video => video.exists).map(video => video.key);

  const verb = options.dryRun ? 'Would upload' : 'Uploading';
  log(`${verb} ${uploads.length} of ${planned.length} exercise video(s) to ${exerciseVideoBucket}; `
    + `${skipped.length} already exist.`);
  for (const video of uploads) log(`  upload: ${video.key}`);
  log(`${options.dryRun ? 'Would change' : 'Changing'} ${keyChanges.length} video_key value(s) in ${exercisesPath}.`);
  for (const change of keyChanges) {
    log(change.from ? `  replace: ${change.exercise} ${change.from} -> ${change.to}` : `  set: ${change.exercise} ${change.to}`);
  }

  if (options.dryRun) {
    log('Dry run: nothing was uploaded and the catalog source was not changed.');
    return { uploaded: uploads.map(video => video.key), skipped, keyChanges };
  }

  const updatedText = keyChanges.length === 0
    ? exercisesText
    : setExerciseVideoKeys(exercisesText, exercisesPath, new Map(keyChanges.map(change => [change.exercise, change.to])));
  const updatedValidation = validateCatalogSource({ exercises: parseExercises(updatedText, exercisesPath), programs });
  if (updatedValidation.errors.length > 0) throw validationFailure(updatedValidation.errors);

  for (const video of uploads) {
    await options.uploader.put(video.key, video.file, exerciseVideoMetadata);
    log(`  uploaded: ${video.key}`);
  }
  if (keyChanges.length > 0) {
    await writeFile(exercisesPath, updatedText);
    log(`Wrote ${keyChanges.length} video_key value(s) to ${exercisesPath}.`);
    log('Next: regenerate the bundled catalog with `npm run catalog -- generate-bundled`, then preview and publish.');
  } else {
    log('The catalog source already links every video; nothing to write.');
  }
  return { uploaded: uploads.map(video => video.key), skipped, keyChanges };
}

export interface CommandResult {
  exitCode: number;
  output: string;
}

/** Runs Wrangler with the given arguments. `--pipe` downloads are discarded, never buffered. */
export type WranglerRunner = (args: string[]) => Promise<CommandResult>;

const workerDirectory = fileURLToPath(new URL('..', import.meta.url));

export const runWrangler: WranglerRunner = args => new Promise((resolve, reject) => {
  const discardStdout = args.includes('--pipe');
  const child = spawn(join(workerDirectory, 'node_modules', '.bin', 'wrangler'), args, {
    cwd: workerDirectory,
    stdio: ['ignore', discardStdout ? 'ignore' : 'pipe', 'pipe'],
  });
  const chunks: Buffer[] = [];
  child.stdout?.on('data', chunk => chunks.push(Buffer.from(chunk)));
  child.stderr?.on('data', chunk => chunks.push(Buffer.from(chunk)));
  child.on('error', reject);
  child.on('close', code => resolve({ exitCode: code ?? 1, output: Buffer.concat(chunks).toString('utf8') }));
});

/** Production uploader using remote Wrangler R2 object commands. */
export function wranglerVideoUploader(
  options: { bucket?: string; run?: WranglerRunner } = {},
): ExerciseVideoUploader {
  const bucket = options.bucket ?? exerciseVideoBucket;
  const run = options.run ?? runWrangler;
  return {
    async exists(key) {
      const result = await run(['r2', 'object', 'get', `${bucket}/${key}`, '--remote', '--pipe']);
      if (result.exitCode === 0) return true;
      if (result.output.includes('The specified key does not exist')) return false;
      throw new Error(`Could not check ${bucket}/${key}:\n${result.output.trim()}`);
    },
    async put(key, file, metadata) {
      const result = await run([
        'r2', 'object', 'put', `${bucket}/${key}`, '--remote', '--file', file,
        '--content-type', metadata.contentType, '--cache-control', metadata.cacheControl,
      ]);
      if (result.exitCode !== 0) throw new Error(`Could not upload ${bucket}/${key}:\n${result.output.trim()}`);
    },
  };
}

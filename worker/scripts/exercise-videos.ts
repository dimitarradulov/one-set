import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import { copyFile, mkdtemp, readdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { isDeepStrictEqual } from 'node:util';
import {
  exerciseThumbnailKey, exerciseVideoKey, isObject, validateCatalogSource, type JsonObject,
} from '../src/catalog-validation.js';
import { parseExercises, readPrograms } from './catalog-source.js';

/** The single public R2 bucket that serves exercise videos and thumbnails (ADR 0003). */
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

/** Thumbnails are cached forever for the same reason as videos. */
export const exerciseThumbnailMetadata: ExerciseVideoMetadata = {
  contentType: 'image/jpeg',
  cacheControl: 'public, max-age=31536000, immutable',
};

/** A kind of content-addressed exercise media: where it is stored and which catalog field links it. */
export interface ExerciseMediaKind {
  /** Singular noun used in log lines and errors. */
  noun: string;
  field: 'video_key' | 'thumbnail_key';
  extension: string;
  objectKey(exerciseKey: string, sha256: string): string;
  metadata: ExerciseVideoMetadata;
}

export const exerciseVideoKind: ExerciseMediaKind = {
  noun: 'video', field: 'video_key', extension: 'mp4', objectKey: exerciseVideoKey, metadata: exerciseVideoMetadata,
};

export const exerciseThumbnailKind: ExerciseMediaKind = {
  noun: 'thumbnail', field: 'thumbnail_key', extension: 'jpg', objectKey: exerciseThumbnailKey,
  metadata: exerciseThumbnailMetadata,
};

/** R2 access for exercise media. Production uses remote Wrangler commands; tests use a fake. */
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

export interface UploadMediaOptions {
  /** Catalog source directory containing exercises.yaml and programs/. */
  source: string;
  dryRun: boolean;
  uploader: ExerciseVideoUploader;
  log?: (line: string) => void;
  /** Print the regenerate/preview/publish reminder after writing keys. Defaults to true. */
  suggestNextSteps?: boolean;
}

export interface UploadVideosOptions extends UploadMediaOptions {
  /** Folder of <exercise-key>.mp4 files. */
  videos: string;
}

export interface UploadThumbnailsOptions extends UploadMediaOptions {
  /** Folder of <exercise-key>.jpg files. */
  thumbnails: string;
}

function validationFailure(errors: string[]): Error {
  return new Error(`Catalog validation failed:\n- ${errors.join('\n- ')}`);
}

function exerciseObjects(exercises: unknown, path: string): JsonObject[] {
  if (!Array.isArray(exercises) || !exercises.every(isObject)) throw new Error(`${path}: expected an exercises list`);
  return exercises;
}

/** Sets `video_key` for the given exercises; see `setExerciseMediaKeys`. */
export function setExerciseVideoKeys(text: string, path: string, videoKeys: Map<string, string>): string {
  return setExerciseMediaKeys(text, path, 'video_key', videoKeys);
}

/**
 * Sets `field` for the given exercises by editing only the affected lines, so the rest of the
 * authored YAML keeps its wrapping, ordering, and flow mappings. The result is parsed back and must
 * differ from the original only in those `field` values.
 */
export function setExerciseMediaKeys(
  text: string, path: string, field: ExerciseMediaKind['field'], mediaKeys: Map<string, string>,
): string {
  const lines = text.split('\n');
  const fieldLine = new RegExp(`^ {4}${field}:`);
  for (const [exerciseKey, mediaKey] of mediaKeys) {
    const start = lines.findIndex(line => line.replace(/\s+$/, '') === `  - key: ${exerciseKey}`);
    if (start === -1) throw new Error(`${path}: cannot find the "  - key: ${exerciseKey}" line to add its ${field}`);
    let end = start + 1;
    while (end < lines.length && !/^ {0,2}\S/.test(lines[end])) end++;
    while (end > start + 1 && lines[end - 1].trim() === '') end--;
    const entry = `    ${field}: ${mediaKey}`;
    const existing = lines.slice(start + 1, end).findIndex(line => fieldLine.test(line));
    if (existing === -1) {
      lines.splice(end, 0, entry);
      continue;
    }
    const index = start + 1 + existing;
    if (index + 1 < end && /^ {5,}\S/.test(lines[index + 1])) {
      throw new Error(`${path}: exercise ${exerciseKey} has a multi-line ${field}; edit it by hand first`);
    }
    lines[index] = entry;
  }
  const updated = lines.join('\n');

  const before = exerciseObjects(parseExercises(text, path), path);
  const after = exerciseObjects(parseExercises(updated, path), path);
  const expected = before.map(exercise => {
    const mediaKey = typeof exercise.key === 'string' ? mediaKeys.get(exercise.key) : undefined;
    return mediaKey === undefined ? exercise : { ...exercise, [field]: mediaKey };
  });
  if (!isDeepStrictEqual(after, expected)) {
    throw new Error(`${path}: writing ${field} values would change other exercise content; nothing was written`);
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
export function uploadExerciseVideos(options: UploadVideosOptions): Promise<UploadVideosResult> {
  return uploadExerciseMedia(exerciseVideoKind, options.videos, options);
}

/**
 * Uploads a folder of `<exercise-key>.jpg` exercise thumbnails to content-addressed R2 keys and
 * links them from the exercise catalog source through `thumbnail_key`.
 */
export function uploadExerciseThumbnails(options: UploadThumbnailsOptions): Promise<UploadVideosResult> {
  return uploadExerciseMedia(exerciseThumbnailKind, options.thumbnails, options);
}

async function uploadExerciseMedia(
  kind: ExerciseMediaKind, folder: string, options: UploadMediaOptions,
): Promise<UploadVideosResult> {
  const log = options.log ?? console.log;
  const exercisesPath = join(options.source, 'exercises.yaml');
  const exercisesText = await readFile(exercisesPath, 'utf8');
  const programs = await readPrograms(options.source);
  const rawExercises = parseExercises(exercisesText, exercisesPath);
  const { errors } = validateCatalogSource({ exercises: rawExercises, programs });
  if (errors.length > 0) throw validationFailure(errors);
  const exercises = new Map(exerciseObjects(rawExercises, exercisesPath)
    .map(exercise => [String(exercise.key), exercise]));

  const entries = (await readdir(folder, { withFileTypes: true }))
    .filter(entry => !entry.name.startsWith('.'))
    .sort((left, right) => left.name.localeCompare(right.name));
  const refused: string[] = [];
  const files: Array<{ exercise: string; file: string }> = [];
  for (const entry of entries) {
    const match = new RegExp(`^(.+)\\.${kind.extension}$`).exec(entry.name);
    if (!entry.isFile() || !match || !exercises.has(match[1])) {
      refused.push(entry.name);
      continue;
    }
    files.push({ exercise: match[1], file: join(folder, entry.name) });
  }
  if (refused.length > 0) {
    throw new Error([
      `Refusing to upload: ${refused.length} file(s) in ${folder} are not named <exercise-key>.${kind.extension} `
        + 'for a catalog exercise. Nothing was uploaded.',
      ...refused.map(name => `- ${name}`),
    ].join('\n'));
  }
  if (files.length === 0) throw new Error(`No <exercise-key>.${kind.extension} files found in ${folder}.`);

  const planned: Array<{ exercise: string; file: string; key: string; exists: boolean }> = [];
  for (const item of files) {
    const key = kind.objectKey(item.exercise, await sha256File(item.file));
    planned.push({ ...item, key, exists: await options.uploader.exists(key) });
  }
  const keyChanges: VideoKeyChange[] = planned
    .filter(item => exercises.get(item.exercise)?.[kind.field] !== item.key)
    .map(item => {
      const from = exercises.get(item.exercise)?.[kind.field];
      return { exercise: item.exercise, ...(typeof from === 'string' ? { from } : {}), to: item.key };
    });
  const uploads = planned.filter(item => !item.exists);
  const skipped = planned.filter(item => item.exists).map(item => item.key);

  const verb = options.dryRun ? 'Would upload' : 'Uploading';
  log(`${verb} ${uploads.length} of ${planned.length} exercise ${kind.noun}(s) to ${exerciseVideoBucket}; `
    + `${skipped.length} already exist.`);
  for (const item of uploads) log(`  upload: ${item.key}`);
  log(`${options.dryRun ? 'Would change' : 'Changing'} ${keyChanges.length} ${kind.field} value(s) in ${exercisesPath}.`);
  for (const change of keyChanges) {
    log(change.from ? `  replace: ${change.exercise} ${change.from} -> ${change.to}` : `  set: ${change.exercise} ${change.to}`);
  }

  if (options.dryRun) {
    log('Dry run: nothing was uploaded and the catalog source was not changed.');
    return { uploaded: uploads.map(item => item.key), skipped, keyChanges };
  }

  const updatedText = keyChanges.length === 0
    ? exercisesText
    : setExerciseMediaKeys(exercisesText, exercisesPath, kind.field, new Map(keyChanges.map(change => [change.exercise, change.to])));
  const updatedValidation = validateCatalogSource({ exercises: parseExercises(updatedText, exercisesPath), programs });
  if (updatedValidation.errors.length > 0) throw validationFailure(updatedValidation.errors);

  for (const item of uploads) {
    await options.uploader.put(item.key, item.file, kind.metadata);
    log(`  uploaded: ${item.key}`);
  }
  if (keyChanges.length > 0) {
    await writeFile(exercisesPath, updatedText);
    log(`Wrote ${keyChanges.length} ${kind.field} value(s) to ${exercisesPath}.`);
    if (options.suggestNextSteps !== false) log('Next: regenerate the bundled catalog with `npm run catalog -- generate-bundled`, then preview and publish.');
  } else {
    log(`The catalog source already links every ${kind.noun}; nothing to write.`);
  }
  return { uploaded: uploads.map(item => item.key), skipped, keyChanges };
}

/**
 * ffmpeg settings that produced the existing exercise video encodes: 720p H.264 High at CRF 26,
 * no audio, with the index at the front so playback can start before the download finishes.
 */
export function exerciseVideoEncodeArguments(master: string, output: string): string[] {
  return [
    '-v', 'error', '-y', '-i', master,
    '-vf', 'scale=-2:720', '-c:v', 'libx264', '-preset', 'slow', '-crf', '26', '-pix_fmt', 'yuv420p',
    '-an', '-movflags', '+faststart', output,
  ];
}

/** Encodes a master clip into an upload-ready exercise video. */
export type ExerciseVideoEncoder = (master: string, output: string) => Promise<void>;

export const ffmpegVideoEncoder: ExerciseVideoEncoder = (master, output) => new Promise((resolve, reject) => {
  const child = spawn('ffmpeg', exerciseVideoEncodeArguments(master, output), { stdio: ['ignore', 'ignore', 'pipe'] });
  const chunks: Buffer[] = [];
  child.stderr.on('data', chunk => chunks.push(Buffer.from(chunk)));
  child.on('error', error => reject(new Error(`Could not run ffmpeg (is it installed?): ${error.message}`)));
  child.on('close', code => code === 0
    ? resolve()
    : reject(new Error(`ffmpeg failed to encode ${master}:\n${Buffer.concat(chunks).toString('utf8').trim()}`)));
});

export interface SetExerciseVideoOptions {
  /** Catalog source directory containing exercises.yaml and programs/. */
  source: string;
  /** Catalog exercise key that should show the video. */
  exercise: string;
  /** The clip. Any file name works; it is staged as `<exercise>.mp4`. */
  file: string;
  /** Encode `file` as a master clip first; otherwise upload it as already encoded. */
  encode: boolean;
  uploader: ExerciseVideoUploader;
  encoder?: ExerciseVideoEncoder;
  log?: (line: string) => void;
}

/**
 * Puts one clip on one exercise: optionally encodes it, uploads it to its content-addressed key and
 * writes the exercise's `video_key`. The clip's own file name does not matter.
 */
export async function setExerciseVideo(options: SetExerciseVideoOptions): Promise<UploadVideosResult> {
  const exercisesPath = join(options.source, 'exercises.yaml');
  const known = exerciseObjects(parseExercises(await readFile(exercisesPath, 'utf8'), exercisesPath), exercisesPath)
    .some(exercise => exercise.key === options.exercise);
  if (!known) throw new Error(`Unknown exercise key "${options.exercise}"; use a key from ${exercisesPath}.`);
  const staging = await mkdtemp(join(tmpdir(), 'oneset-set-video-'));
  try {
    const staged = join(staging, `${options.exercise}.mp4`);
    if (options.encode) {
      (options.log ?? console.log)(`Encoding ${options.file}...`);
      await (options.encoder ?? ffmpegVideoEncoder)(options.file, staged);
    } else {
      await copyFile(options.file, staged);
    }
    return await uploadExerciseVideos({
      source: options.source, videos: staging, dryRun: false, uploader: options.uploader, log: options.log,
      suggestNextSteps: false,
    });
  } finally {
    await rm(staging, { recursive: true, force: true });
  }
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

/** A Cloudflare server error or dropped connection, which is worth trying again. */
function isTransientWranglerFailure(output: string): boolean {
  return /\b5\d\d\b|Bad Gateway|Service Unavailable|Gateway Timeout|ECONNRESET|ETIMEDOUT|socket hang up/i.test(output);
}

/** Production uploader using remote Wrangler R2 object commands. Transient failures are retried. */
export function wranglerVideoUploader(
  options: { run?: WranglerRunner; attempts?: number } = {},
): ExerciseVideoUploader {
  const bucket = exerciseVideoBucket;
  const attempts = options.attempts ?? 3;
  const run: WranglerRunner = async args => {
    let result = await (options.run ?? runWrangler)(args);
    for (let attempt = 1; attempt < attempts && result.exitCode !== 0 && isTransientWranglerFailure(result.output); attempt++) {
      result = await (options.run ?? runWrangler)(args);
    }
    return result;
  };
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

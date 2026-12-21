#!/usr/bin/env node
import { createHash } from 'node:crypto';
import { existsSync } from 'node:fs';
import { readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { validateCatalogSource } from '../src/catalog-validation.js';
import { generateBundledSwift } from '../src/catalog-generation.js';
import { readCatalog } from './catalog-source.js';
import {
  setExerciseVideo, uploadExerciseThumbnails, uploadExerciseVideos, wranglerVideoUploader,
} from './exercise-videos.js';

interface PreviewResult {
  preview_id: string;
  backend_fingerprint: string;
  changes: Array<{
    kind: string;
    program_key?: string;
    program_name?: string;
    workout_key?: string;
    workout_name?: string;
    name?: string;
    detail?: string;
  }>;
  affected_programs: string[];
}

function sha256(value: string): string {
  return createHash('sha256').update(value).digest('hex');
}

function parseArguments(args: string[]): { command: string; options: Map<string, string> } {
  const [command, ...tail] = args;
  const options = new Map<string, string>();
  for (let index = 0; index < tail.length; index++) {
    const key = tail[index];
    if (key === '--check' || key === '--dry-run' || key === '--encode') {
      options.set(key.slice(2), 'true');
      continue;
    }
    if (!key.startsWith('--') || index + 1 >= tail.length) throw new Error(`Unexpected argument ${key}`);
    options.set(key.slice(2), tail[++index]);
  }
  return { command: command ?? '', options };
}

function envBinding(prefix: string, environment: string): string | undefined {
  return process.env[`${prefix}_${environment.toUpperCase().replaceAll('-', '_')}`];
}

function usage(): string {
  return [
    'Usage:',
    '  npm run catalog -- generate-bundled [--source <directory>] [--output <path>] [--check]',
    '  npm run catalog -- preview --environment <name> [--source <directory>] [--preview-file <path>]',
    '  npm run catalog -- publish --environment <name> [--source <directory>] [--preview-file <path>]',
    '  npm run catalog -- upload-videos --videos <directory> [--source <directory>] [--dry-run]',
    '  npm run catalog -- upload-thumbnails --thumbnails <directory> [--source <directory>] [--dry-run]',
    '  npm run catalog -- set-video --exercise <key> --file <clip.mp4> [--encode] [--publish <environment>]',
  ].join('\n');
}

async function generateBundledCommand(options: Map<string, string>): Promise<void> {
  const sourceDirectory = resolve(options.get('source') ?? 'catalog');
  const output = resolve(options.get('output') ?? '../OneSet/Services/Catalog/BundledProgramCatalog.swift');
  const rawCatalog = await readCatalog(sourceDirectory);
  const { catalog, errors } = validateCatalogSource(rawCatalog);
  if (errors.length > 0 || !catalog) throw new Error(`Catalog validation failed:\n- ${errors.join('\n- ')}`);
  const generated = generateBundledSwift(catalog);
  if (options.get('check') === 'true') {
    let current: string;
    try {
      current = await readFile(output, 'utf8');
    } catch {
      throw new Error(`Generated fallback is missing: ${output}`);
    }
    if (current !== generated) throw new Error(`Generated fallback is stale: ${output}; run generate-bundled.`);
    console.log(`Bundled fallback matches ${sourceDirectory}.`);
    return;
  }
  await writeFile(output, generated);
  console.log(`Generated bundled fallback: ${output}`);
}

interface CatalogTarget {
  environment: string;
  sourceDirectory: string;
  previewFile: string;
}

async function catalogRequest(target: CatalogTarget) {
  const { environment, sourceDirectory } = target;
  if (!/^[a-z][a-z0-9-]*$/.test(environment)) throw new Error(usage());
  const baseURL = envBinding('ONESET_CATALOG_API', environment);
  const token = envBinding('ONESET_CATALOG_PUBLISH_TOKEN', environment);
  if (!baseURL || !token) {
    throw new Error(`Set ONESET_CATALOG_API_${environment.toUpperCase().replaceAll('-', '_')} and its publisher token.`);
  }
  const rawCatalog = await readCatalog(sourceDirectory);
  const { catalog, errors: validation } = validateCatalogSource(rawCatalog);
  if (validation.length > 0) throw new Error(`Catalog validation failed:\n- ${validation.join('\n- ')}`);
  if (!catalog) throw new Error('Catalog validation failed.');
  const sourceFingerprint = sha256(JSON.stringify(catalog));
  const headers = { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' };
  return { baseURL, catalog, sourceFingerprint, headers };
}

async function previewCommand(target: CatalogTarget): Promise<void> {
  const { environment, sourceDirectory, previewFile } = target;
  const { baseURL, catalog, sourceFingerprint, headers } = await catalogRequest(target);
  const response = await fetch(new URL('/v1/maintenance/catalog/preview', baseURL), {
    method: 'POST', headers, body: JSON.stringify({ source: catalog, source_fingerprint: sourceFingerprint }),
  });
  const result = await response.json() as Partial<PreviewResult> & { error?: { code?: string } };
  if (!response.ok || !result.preview_id || !result.backend_fingerprint) {
    throw new Error(`Preview failed (${response.status}): ${result.error?.code ?? 'TEMPORARY_FAILURE'}`);
  }
  await writeFile(previewFile, JSON.stringify({
    environment, source_directory: sourceDirectory, source_fingerprint: sourceFingerprint,
    backend_fingerprint: result.backend_fingerprint, preview_id: result.preview_id,
  }, null, 2) + '\n');
  console.log(`Preview for ${environment}`);
  for (const change of result.changes ?? []) {
    const location = [
      change.program_name ? `${change.program_name} (${change.program_key})` : undefined,
      change.workout_name ? `${change.workout_name} (${change.workout_key})` : undefined,
    ].filter(Boolean).join(' / ');
    const subject = change.name && change.name !== change.program_name && change.name !== change.workout_name
      ? change.name : undefined;
    const label = [location, subject].filter(Boolean).join(' / ') || change.program_key || 'catalog';
    const detail = change.detail ? ` - ${change.detail}` : '';
    console.log(`  ${change.kind}: ${label}${detail}`);
  }
  console.log(`Affected programs: ${(result.affected_programs ?? []).join(', ') || 'none'}`);
  console.log(`Preview ID: ${result.preview_id}`);
  console.log(`Review file: ${previewFile}`);
}

async function publishCommand(target: CatalogTarget): Promise<void> {
  const { environment, previewFile } = target;
  const { baseURL, catalog, sourceFingerprint, headers } = await catalogRequest(target);
  let review: { environment?: string; source_fingerprint?: string; backend_fingerprint?: string; preview_id?: string };
  try {
    review = JSON.parse(await readFile(previewFile, 'utf8')) as typeof review;
  } catch {
    throw new Error(`Read a preview first: ${previewFile} is missing or invalid.`);
  }
  if (review.environment !== environment || review.source_fingerprint !== sourceFingerprint
      || !review.backend_fingerprint || !review.preview_id) {
    throw new Error('The source or environment changed since preview; run preview again.');
  }
  const response = await fetch(new URL('/v1/maintenance/catalog/publish', baseURL), {
    method: 'POST', headers,
    body: JSON.stringify({ source: catalog, source_fingerprint: sourceFingerprint,
      backend_fingerprint: review.backend_fingerprint, preview_id: review.preview_id }),
  });
  const result = await response.json() as { publication_id?: string; error?: { code?: string } };
  if (!response.ok || !result.publication_id) {
    throw new Error(`Publish failed (${response.status}): ${result.error?.code ?? 'TEMPORARY_FAILURE'}`);
  }
  console.log(`Published catalog to ${environment}: ${result.publication_id}`);
}

async function main(args: string[]): Promise<void> {
  const { command, options } = parseArguments(args);
  if (command === 'generate-bundled') {
    await generateBundledCommand(options);
    return;
  }
  if (command === 'upload-videos') {
    const videos = options.get('videos');
    if (!videos) throw new Error(usage());
    await uploadExerciseVideos({
      source: resolve(options.get('source') ?? 'catalog'),
      videos: resolve(videos),
      dryRun: options.get('dry-run') === 'true',
      uploader: wranglerVideoUploader(),
    });
    return;
  }
  if (command === 'upload-thumbnails') {
    const thumbnails = options.get('thumbnails');
    if (!thumbnails) throw new Error(usage());
    await uploadExerciseThumbnails({
      source: resolve(options.get('source') ?? 'catalog'),
      thumbnails: resolve(thumbnails),
      dryRun: options.get('dry-run') === 'true',
      uploader: wranglerVideoUploader(),
    });
    return;
  }
  if (command === 'set-video') {
    const exercise = options.get('exercise');
    const file = options.get('file');
    if (!exercise || !file) throw new Error(usage());
    const publishTo = options.get('publish');
    const target = publishTo ? {
      environment: publishTo,
      sourceDirectory: resolve(options.get('source') ?? 'catalog'),
      previewFile: resolve(options.get('preview-file') ?? '.oneset-catalog-preview.json'),
    } : undefined;
    if (target) await catalogRequest(target); // Fail on missing credentials before uploading anything.
    await setExerciseVideo({
      source: resolve(options.get('source') ?? 'catalog'),
      exercise,
      file: resolve(file),
      encode: options.get('encode') === 'true',
      uploader: wranglerVideoUploader(),
    });
    await generateBundledCommand(new Map(options.has('source') ? [['source', options.get('source')!]] : []));
    if (!target) {
      console.log('Not published. Add --publish development to push the change to the catalog API.');
      return;
    }
    await previewCommand(target);
    await publishCommand(target);
    return;
  }
  const environment = options.get('environment');
  if (!['preview', 'publish'].includes(command) || !environment) throw new Error(usage());
  const catalogOptions = {
    environment,
    sourceDirectory: resolve(options.get('source') ?? 'catalog'),
    previewFile: resolve(options.get('preview-file') ?? '.oneset-catalog-preview.json'),
  };
  if (command === 'preview') await previewCommand(catalogOptions);
  else await publishCommand(catalogOptions);
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  // Optional, git-ignored publisher settings so they need not be exported in every shell.
  // Variables already set in the shell take precedence.
  const publisherSettings = resolve('.env.catalog');
  if (existsSync(publisherSettings)) process.loadEnvFile(publisherSettings);
  main(process.argv.slice(2)).catch(error => {
    console.error(error instanceof Error ? error.message : String(error));
    process.exitCode = 1;
  });
}

import { readdir, readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { parse } from 'yaml';
import type { JsonObject } from '../src/catalog-validation.js';

export function isObject(value: unknown): value is JsonObject {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

export function parseYaml(text: string, file: string): unknown {
  try {
    return parse(text, { uniqueKeys: true });
  } catch (error) {
    throw new Error(`${file}: ${error instanceof Error ? error.message : 'invalid YAML'}`);
  }
}

export async function readPrograms(directory: string): Promise<JsonObject[]> {
  const programDirectory = join(directory, 'programs');
  const files = (await readdir(programDirectory)).filter(file => file.endsWith('.yaml')).sort();
  if (files.length === 0) throw new Error(`${programDirectory}: no .yaml program files found`);
  const programs: JsonObject[] = [];
  for (const file of files) {
    const path = join(programDirectory, file);
    const document = parseYaml(await readFile(path, 'utf8'), path);
    if (!isObject(document)) throw new Error(`${path}: expected a program object`);
    programs.push(document);
  }
  return programs;
}

export function parseExercises(text: string, path: string): unknown {
  const document = parseYaml(text, path);
  if (!isObject(document)) throw new Error(`${path}: expected an object`);
  return document.exercises;
}

export async function readCatalog(directory: string): Promise<JsonObject> {
  const exercisePath = join(directory, 'exercises.yaml');
  const exercises = parseExercises(await readFile(exercisePath, 'utf8'), exercisePath);
  return { exercises, programs: await readPrograms(directory) };
}

import { randomUUID } from 'crypto';
import { mkdir, readFile, rm, writeFile } from 'fs/promises';
import { join } from 'path';
import { BadRequestException, NotFoundException } from '@nestjs/common';

/**
 * Where uploaded receipt pictures live. With FILE_STORAGE_DIR set they are files in that private folder
 * (never served directly) and the database keeps only a reference; without it they stay in the database.
 * Pictures saved before the folder was set keep working.
 */
const REF = /^file:([\w-]+)\/([\w-]+)$/;

export async function keepFile(owner: string, base64: string | null | undefined): Promise<string | null | undefined> {
  if (!base64) return base64;
  if (base64.startsWith('file:')) throw new BadRequestException('That is not a picture');
  const dir = process.env.FILE_STORAGE_DIR;
  if (!dir) return base64;
  const name = randomUUID();
  await mkdir(join(dir, owner), { recursive: true });
  await writeFile(join(dir, owner, name), Buffer.from(base64, 'base64'), { mode: 0o600 });
  return `file:${owner}/${name}`;
}

/** The picture as base64, whichever way it was stored. A reference only opens for the owner it belongs to. */
export async function openFile(owner: string, stored: string): Promise<string> {
  if (!stored.startsWith('file:')) return stored;
  const m = REF.exec(stored);
  const dir = process.env.FILE_STORAGE_DIR;
  if (!m || m[1] !== owner || !dir) throw new NotFoundException('The picture is not available');
  try {
    return (await readFile(join(dir, m[1], m[2]))).toString('base64');
  } catch {
    throw new NotFoundException('The picture is not available');
  }
}

export async function dropFile(owner: string, stored: string | null | undefined) {
  const m = REF.exec(stored ?? '');
  const dir = process.env.FILE_STORAGE_DIR;
  if (m && m[1] === owner && dir) await rm(join(dir, m[1], m[2]), { force: true });
}

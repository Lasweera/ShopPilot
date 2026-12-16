import { BadRequestException } from '@nestjs/common';
import { createCipheriv, createDecipheriv, randomBytes, scryptSync } from 'crypto';

const FORMAT = 'shoppilot-backup-encrypted-v1';

// scrypt, with the work factor OWASP lists as a floor, to turn a passphrase into a key.
const key = (passphrase: string, salt: Buffer) => scryptSync(passphrase, salt, 32, { N: 32768, r: 8, p: 1, maxmem: 64 * 1024 * 1024 });

export const isEncryptedBackup = (file: unknown): file is Envelope => !!file && typeof file === 'object' && (file as { format?: string }).format === FORMAT;

export interface Envelope {
  format: string;
  exportedAt: string;
  salt: string;
  iv: string;
  tag: string;
  data: string;
}

/** Locks a backup with a passphrase. Without it the file is unreadable, here or anywhere. */
export function encryptBackup(backup: unknown, passphrase: string): Envelope {
  if (passphrase.length < 8) throw new BadRequestException('The passphrase needs at least 8 characters');
  const salt = randomBytes(16);
  const iv = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', key(passphrase, salt), iv);
  const data = Buffer.concat([cipher.update(JSON.stringify(backup), 'utf8'), cipher.final()]);
  return { format: FORMAT, exportedAt: new Date().toISOString(), salt: salt.toString('base64'), iv: iv.toString('base64'), tag: cipher.getAuthTag().toString('base64'), data: data.toString('base64') };
}

export function decryptBackup(file: Envelope, passphrase: string): Record<string, unknown> {
  try {
    const decipher = createDecipheriv('aes-256-gcm', key(passphrase, Buffer.from(file.salt, 'base64')), Buffer.from(file.iv, 'base64'));
    decipher.setAuthTag(Buffer.from(file.tag, 'base64'));
    return JSON.parse(Buffer.concat([decipher.update(Buffer.from(file.data, 'base64')), decipher.final()]).toString('utf8'));
  } catch {
    // A wrong passphrase and a damaged file look the same, on purpose.
    throw new BadRequestException('That passphrase does not open this backup, or the file is damaged.');
  }
}

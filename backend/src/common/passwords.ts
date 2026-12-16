import * as bcrypt from 'bcryptjs';
import * as nodeCrypto from 'crypto';
import { randomBytes, timingSafeEqual } from 'crypto';

// Built into Node 24.7 and later; the type definitions don't list it yet.
type Argon2 = (algorithm: string, options: Record<string, unknown>, cb: (err: Error | null, out: Buffer) => void) => void;
const argon2 = (nodeCrypto as unknown as { argon2: Argon2 }).argon2;

// Argon2id with the parameters OWASP lists as a floor.
const PARAMS = { memory: 19456, passes: 2, parallelism: 1, tagLength: 32 };

function derive(password: string, nonce: Buffer): Promise<Buffer> {
  return new Promise((resolve, reject) => argon2('argon2id', { message: password, nonce, ...PARAMS }, (err, out) => (err ? reject(err) : resolve(out))));
}

export async function hashPassword(password: string) {
  const nonce = randomBytes(16);
  return `argon2id$${nonce.toString('base64')}$${(await derive(password, nonce)).toString('base64')}`;
}

/** Checks a password against a stored hash, whichever kind it is. */
export async function checkPassword(password: string, stored: string) {
  if (!stored.startsWith('argon2id$')) return bcrypt.compare(password, stored);
  const [, nonce, tag] = stored.split('$');
  if (!nonce || !tag) return false;
  const again = await derive(password, Buffer.from(nonce, 'base64'));
  const want = Buffer.from(tag, 'base64');
  return again.length === want.length && timingSafeEqual(again, want);
}

/** Older bcrypt hashes are replaced with Argon2id the next time their owner signs in. */
export const needsRehash = (stored: string) => !stored.startsWith('argon2id$');

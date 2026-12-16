import * as nodeCrypto from 'crypto';
import { createHmac, randomBytes, timingSafeEqual } from 'crypto';

// Built into Node 24.7 and later; the type definitions don't list it yet.
const argon2Sync = (nodeCrypto as unknown as { argon2Sync: (algorithm: string, options: Record<string, unknown>) => Buffer }).argon2Sync;

const B32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

export function base32(bytes: Buffer) {
  let bits = '';
  for (const b of bytes) bits += b.toString(2).padStart(8, '0');
  let out = '';
  for (let i = 0; i < bits.length; i += 5) out += B32[parseInt(bits.slice(i, i + 5).padEnd(5, '0'), 2)];
  return out;
}

function unbase32(text: string) {
  let bits = '';
  for (const c of text.replace(/=+$/, '').toUpperCase()) bits += B32.indexOf(c).toString(2).padStart(5, '0');
  const bytes: number[] = [];
  for (let i = 0; i + 8 <= bits.length; i += 8) bytes.push(parseInt(bits.slice(i, i + 8), 2));
  return Buffer.from(bytes);
}

export const newTotpSecret = () => base32(randomBytes(20));

/** The six digits an authenticator app shows for this moment (RFC 6238). */
export function totp(secret: string, at = Date.now()) {
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(Math.floor(at / 30000)));
  const h = createHmac('sha1', unbase32(secret)).update(counter).digest();
  const o = h[h.length - 1] & 15;
  const n = ((h[o] & 0x7f) << 24) | (h[o + 1] << 16) | (h[o + 2] << 8) | h[o + 3];
  return String(n % 1_000_000).padStart(6, '0');
}

/** Accepts the code for now and one step either side, for clock drift. */
export function checkTotp(secret: string, code: string, at = Date.now()) {
  if (!/^\d{6}$/.test(code)) return false;
  return [-1, 0, 1].some((step) => {
    const expected = Buffer.from(totp(secret, at + step * 30000));
    return timingSafeEqual(expected, Buffer.from(code));
  });
}

// Argon2id, with the parameters OWASP lists as a floor.
const PARAMS = { memory: 19456, passes: 2, parallelism: 1, tagLength: 32 };

export function hashPassword(password: string) {
  const nonce = randomBytes(16);
  const tag = argon2Sync('argon2id', { message: password, nonce, ...PARAMS });
  return `argon2id$${nonce.toString('base64')}$${tag.toString('base64')}`;
}

export function checkPassword(password: string, stored: string) {
  const [kind, nonce, tag] = stored.split('$');
  if (kind !== 'argon2id' || !nonce || !tag) return false;
  const again = argon2Sync('argon2id', { message: password, nonce: Buffer.from(nonce, 'base64'), ...PARAMS });
  const want = Buffer.from(tag, 'base64');
  return again.length === want.length && timingSafeEqual(again, want);
}

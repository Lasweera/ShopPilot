import { createPrivateKey, createPublicKey, generateKeyPairSync, sign, verify, KeyObject } from 'crypto';

/**
 * The licence signing key. The private half only ever lives on the server (in
 * the environment); the app carries the public half and checks keys offline.
 */
let cached: { priv: KeyObject; pub: KeyObject } | null = null;

export function licenseKeys() {
  if (cached) return cached;
  const raw = process.env.LICENSE_PRIVATE_KEY;
  if (!raw) {
    if (process.env.NODE_ENV === 'production') throw new Error('LICENSE_PRIVATE_KEY is not set');
    // Development only: a throwaway key, so keys die with the process.
    const pair = generateKeyPairSync('ed25519');
    console.warn('LICENSE_PRIVATE_KEY is not set: using a temporary licence key. Licences will not survive a restart.');
    return (cached = { priv: pair.privateKey, pub: pair.publicKey });
  }
  const pem = raw.includes('BEGIN') ? raw.replace(/\\n/g, '\n') : Buffer.from(raw, 'base64').toString('utf8');
  const priv = createPrivateKey(pem);
  return (cached = { priv, pub: createPublicKey(priv) });
}

/** The public key as 32 raw bytes, base64url, for the app to embed. */
export function publicKeyRaw() {
  const der = licenseKeys().pub.export({ type: 'spki', format: 'der' });
  return Buffer.from(der.subarray(der.length - 32)).toString('base64url');
}

export interface LicenseClaims {
  v: 1;
  /** licence id */
  id: string;
  /** business id */
  biz: string;
  plan: string;
  dev: number;
  usr: number;
  brn: number;
  iat: number;
}

const PREFIX = 'SP1';

export function signLicense(claims: LicenseClaims) {
  const body = Buffer.from(JSON.stringify(claims)).toString('base64url');
  const sig = sign(null, Buffer.from(`${PREFIX}.${body}`), licenseKeys().priv).toString('base64url');
  return `${PREFIX}.${body}.${sig}`;
}

/** The claims, or null if the key is not one we signed. */
export function readLicense(key: string): LicenseClaims | null {
  const parts = key.replace(/\s+/g, '').split('.');
  if (parts.length !== 3 || parts[0] !== PREFIX) return null;
  try {
    if (!verify(null, Buffer.from(`${PREFIX}.${parts[1]}`), licenseKeys().pub, Buffer.from(parts[2], 'base64url'))) return null;
    const claims = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8'));
    return claims?.v === 1 && typeof claims.biz === 'string' ? claims : null;
  } catch {
    return null;
  }
}

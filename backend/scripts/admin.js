// Set-up commands for the ShopPilot operator. Run from the backend folder:
//   node scripts/admin.js create-admin you@example.com "Your Name" SUPER_ADMIN
//   node scripts/admin.js create-plan standard "Standard" 25000 2 5 1
//   node scripts/admin.js make-keys
require('dotenv').config();
const { randomBytes, generateKeyPairSync, argon2Sync } = require('crypto');
const { PrismaClient } = require('@prisma/client');

const B32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
const base32 = (bytes) => {
  let bits = '';
  for (const b of bytes) bits += b.toString(2).padStart(8, '0');
  let out = '';
  for (let i = 0; i < bits.length; i += 5) out += B32[parseInt(bits.slice(i, i + 5).padEnd(5, '0'), 2)];
  return out;
};
const hash = (password) => {
  const nonce = randomBytes(16);
  const tag = argon2Sync('argon2id', { message: password, nonce, memory: 19456, passes: 2, parallelism: 1, tagLength: 32 });
  return `argon2id$${nonce.toString('base64')}$${tag.toString('base64')}`;
};

async function main() {
  const [cmd, ...a] = process.argv.slice(2);
  if (cmd === 'make-keys') {
    const { privateKey } = generateKeyPairSync('ed25519');
    const pem = privateKey.export({ type: 'pkcs8', format: 'pem' });
    console.log('Add this line to .env (keep it secret, never commit it):\n');
    console.log('LICENSE_PRIVATE_KEY=' + Buffer.from(pem).toString('base64'));
    return;
  }
  const prisma = new PrismaClient();
  try {
    if (cmd === 'create-admin') {
      const [email, name, role = 'SUPER_ADMIN'] = a;
      if (!email || !name || !['SUPER_ADMIN', 'FINANCE', 'SUPPORT'].includes(role)) throw new Error('Usage: create-admin <email> "<name>" [SUPER_ADMIN|FINANCE|SUPPORT]');
      const password = randomBytes(12).toString('base64url');
      const secret = base32(randomBytes(20));
      await prisma.adminUser.create({ data: { email: email.toLowerCase(), name, role, passwordHash: hash(password), mfaSecret: secret } });
      console.log(`Created ${role} ${email}\n`);
      console.log('Password (shown once):', password);
      console.log('Authenticator key  :', secret);
      console.log(`Or scan: otpauth://totp/ShopPilot%20Admin:${encodeURIComponent(email)}?secret=${secret}&issuer=ShopPilot%20Admin`);
    } else if (cmd === 'create-plan') {
      const [code, name, amount, devices, users, branches] = a;
      if (!code || !name || !amount) throw new Error('Usage: create-plan <code> "<name>" <amount> [devices] [users] [branches]');
      await prisma.licensePlan.upsert({
        where: { code },
        create: { code, name, amount, maxDevices: +(devices ?? 2), maxUsers: +(users ?? 5), maxBranches: +(branches ?? 1) },
        update: { name, amount, maxDevices: +(devices ?? 2), maxUsers: +(users ?? 5), maxBranches: +(branches ?? 1) },
      });
      console.log('Saved plan', code);
    } else {
      throw new Error('Commands: make-keys, create-admin, create-plan');
    }
  } finally {
    await prisma.$disconnect();
  }
}
main().catch((e) => {
  console.error(e.message);
  process.exit(1);
});

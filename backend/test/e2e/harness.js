// Starts the real server against a throwaway database and gives a test a small client.
//
//   TEST_DATABASE_URL=postgresql://user:pass@localhost:5432/postgres npm run test:e2e
//
// The user needs permission to create databases. Without TEST_DATABASE_URL it falls back to the
// `embedded-postgres` package, if that is installed.
const { execSync, spawn } = require('child_process');
const assert = require('assert');
const path = require('path');
const root = path.join(__dirname, '..', '..');

async function database(name) {
  const base = process.env.TEST_DATABASE_URL;
  if (base) {
    const { PrismaClient } = require('@prisma/client');
    const admin = new PrismaClient({ datasources: { db: { url: base } } });
    const dbName = `shoppilot_test_${name}_${Date.now()}_${Math.floor(Math.random() * 1e4)}`;
    await admin.$executeRawUnsafe(`CREATE DATABASE "${dbName}"`);
    const url = new URL(base);
    url.pathname = '/' + dbName;
    return {
      url: url.toString(),
      stop: async () => {
        await admin.$executeRawUnsafe(`DROP DATABASE IF EXISTS "${dbName}" WITH (FORCE)`).catch(() => {});
        await admin.$disconnect();
      },
    };
  }
  const EP = require('embedded-postgres').default;
  const port = 54340 + Math.floor(Math.random() * 400);
  const pg = new EP({ databaseDir: path.join(root, 'test', '.pg_' + name + Date.now()), user: 'u', password: 'p', port, persistent: false });
  await pg.initialise();
  await pg.start();
  await pg.createDatabase('t');
  return { url: `postgresql://u:p@localhost:${port}/t`, stop: () => pg.stop() };
}

module.exports = async function run(name, test) {
  const http = 3300 + Math.floor(Math.random() * 600);
  const db = await database(name);
  const env = { ...process.env, DATABASE_URL: db.url, JWT_SECRET: 'test-only-secret-test-only-secret-1', PORT: String(http) };
  let api;
  try {
    execSync('npx prisma migrate deploy', { env, cwd: root, stdio: 'ignore' });
    console.log('drift:', execSync(`npx prisma migrate diff --from-url "${env.DATABASE_URL}" --to-schema-datamodel prisma/schema.prisma`, { env, cwd: root }).toString().trim());
    api = spawn('node', ['dist/main'], { env, cwd: root, stdio: ['ignore', 'ignore', 'inherit'] });
    const base = `http://localhost:${http}/api/v1`;
    for (let i = 0; i < 80; i++) {
      try { await fetch(base + '/health'); break; } catch { await new Promise((r) => setTimeout(r, 500)); }
    }
    const t = { token: undefined };
    t.call = async (method, p, body) => {
      const r = await fetch(base + p, { method, headers: { 'content-type': 'application/json', ...(t.token ? { authorization: 'Bearer ' + t.token } : {}) }, body: body && JSON.stringify(body) });
      const text = await r.text();
      let parsed; try { parsed = JSON.parse(text); } catch { parsed = text; }
      return { status: r.status, body: parsed };
    };
    t.ok = async (...a) => { const r = await t.call(...a); assert(r.status < 300, a[0] + ' ' + a[1] + ' ' + JSON.stringify(r.body)); return r.body; };
    t.fails = async (status, ...a) => { const r = await t.call(...a); assert.strictEqual(r.status, status, a[1] + ' ' + JSON.stringify(r.body)); return r.body; };
    t.base = base;
    t.owner = t.token = (await t.ok('POST', '/auth/register', { businessName: 'T', name: 'Owner', email: 'o@example.test', password: 'testpass123' })).accessToken;
    t.me = await t.ok('GET', '/business/me');
    const { PrismaClient } = require('@prisma/client');
    t.db = new PrismaClient({ datasources: { db: { url: env.DATABASE_URL } } });
    await t.db.user.create({ data: { name: 'Cash', email: 'c@example.test', password: await require('bcryptjs').hash('testpass123', 4), role: 'CASHIER', businessId: t.me.id } });
    t.token = undefined;
    t.cashier = (await t.ok('POST', '/auth/login', { email: 'c@example.test', password: 'testpass123' })).accessToken;
    t.token = t.owner;
    await test(t, assert);
    await t.db.$disconnect();
    console.log(name, 'ALL PASSED');
  } finally {
    if (api) api.kill();
    await db.stop();
  }
};

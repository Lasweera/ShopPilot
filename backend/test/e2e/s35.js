// Background imports, receipt pictures kept as private files, and metrics behind a token.
const fs = require('fs');
const os = require('os');
const path = require('path');
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'shoppilot-files-'));
process.env.FILE_STORAGE_DIR = dir;
process.env.METRICS_TOKEN = 'metrics-test-token';
require('./harness')('s35', async (t, assert) => {
  const { ok, fails } = t;
  const get = async (p, headers) => {
    const r = await fetch(t.base + p, { headers });
    return { status: r.status, text: await r.text() };
  };
  const r = await fetch(t.base + '/items/import', { method: 'POST', headers: { 'content-type': 'application/json', authorization: 'Bearer ' + t.token, 'x-background': '1' }, body: JSON.stringify({ rows: Array.from({ length: 300 }, (_, i) => ({ name: 'Bulk ' + i, basePrice: 10, sku: 'B' + i })) }) });
  const { jobId } = await r.json();
  assert(jobId, 'a job id comes back');
  let job;
  for (let i = 0; i < 120; i++) {
    job = await ok('GET', '/jobs/' + jobId);
    if (job.status !== 'RUNNING') break;
    await new Promise((res) => setTimeout(res, 500));
  }
  assert.strictEqual(job.status, 'DONE', JSON.stringify(job));
  assert.strictEqual(job.result.created, 300);
  // someone else in the shop cannot read it
  t.token = t.cashier;
  await fails(404, 'GET', '/jobs/' + jobId);
  t.token = t.owner;

  const picture = Buffer.from('not really a jpeg').toString('base64');
  const e = await ok('POST', '/expenses', { clientRef: '11111111-1111-4111-8111-111111111111', amount: 50, category: 'Other', paymentMethod: 'CARD', date: new Date().toISOString(), attachmentBase64: picture });
  const row = await t.db.expense.findUnique({ where: { id: e.id } });
  assert(row.attachmentBase64.startsWith('file:' + t.me.id + '/'), row.attachmentBase64);
  assert.strictEqual(fs.readdirSync(path.join(dir, t.me.id)).length, 1);
  assert.strictEqual((await ok('GET', `/expenses/${e.id}/attachment`)).attachmentBase64, picture);
  // a reference into another shop's folder does not open
  await t.db.expense.update({ where: { id: e.id }, data: { attachmentBase64: 'file:someone-else/abc' } });
  await fails(404, 'GET', `/expenses/${e.id}/attachment`);
  await t.db.expense.update({ where: { id: e.id }, data: { attachmentBase64: row.attachmentBase64 } });
  await ok('DELETE', `/expenses/${e.id}`);
  assert.strictEqual(fs.readdirSync(path.join(dir, t.me.id)).length, 0);

  assert.strictEqual((await get('/metrics')).status, 404);
  assert.strictEqual((await get('/metrics', { authorization: 'Bearer wrong' })).status, 404);
  const m = await get('/metrics', { authorization: 'Bearer metrics-test-token' });
  assert.strictEqual(m.status, 200);
  assert(m.text.includes('shoppilot_http_requests_total{status="2xx"}'), m.text);
  fs.rmSync(dir, { recursive: true, force: true });
});

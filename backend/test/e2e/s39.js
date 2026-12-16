// Tills behind one router each get their own rate limit; strangers and made-up tokens share the address's.
delete process.env.NODE_ENV;
process.env.TRUST_PROXY = '1';
process.env.RATE_LIMIT_PER_IP = '500';
require('./harness')('s39', async (t, assert) => {
  const ip = '10.20.30.40';
  const send = async (path, token, body) => (await fetch(t.base + path, { method: body ? 'POST' : 'GET', headers: { 'x-forwarded-for': ip, 'content-type': 'application/json', ...(token ? { authorization: 'Bearer ' + token } : {}) }, body: body && JSON.stringify(body) })).status;
  const many = async (n, path, token) => {
    const seen = {};
    for (let i = 0; i < n; i++) { const s = await send(path, token); seen[s] = (seen[s] || 0) + 1; }
    return seen;
  };
  const till1 = t.owner, till2 = t.cashier;
  assert.deepStrictEqual(await many(299, '/business/me', till1), { 200: 299 }, 'a till gets 300 a minute (the harness already used one)');
  assert.strictEqual(await send('/business/me', till1), 429);
  assert.deepStrictEqual(await many(10, '/business/me', till2), { 200: 10 }, 'another till on the same router is not affected');
  assert.deepStrictEqual(await many(100, '/health'), { 200: 100 }, 'no sign-in: counted by address');
  assert.strictEqual(await send('/health'), 429);
  assert.strictEqual(await send('/health', 'made.up.token'), 429, 'a made-up token gets no allowance of its own');
  // 409 let through so far; the address stops at 500 whoever is asking.
  assert.deepStrictEqual(await many(100, '/business/me', till2), { 200: 91, 429: 9 }, 'the ceiling for one address');
});

require('./harness')('s13', async (t, assert) => {
  const { ok, fails } = t;
  const me = await ok('GET', '/business/me');
  assert.deepStrictEqual([me.advancedMode, me.aiFeatures], [false, false]);
  assert.deepStrictEqual(await ok('GET', '/capture'), { ready: false });
  // The helpers are refused while switched off, whatever the key says.
  await fails(403, 'POST', '/capture/invoice', { data: 'aGk=', mediaType: 'image/png' });
  const answer = await ok('POST', '/insights/ask', { question: 'tell me something clever', tzOffset: 0 });
  assert(/switched on in Settings/.test(answer.answer), answer.answer);

  const on = await ok('PATCH', '/business/me', { advancedMode: true, aiFeatures: true });
  assert.deepStrictEqual([on.advancedMode, on.aiFeatures], [true, true]);
  // On, but nothing to ask without a key on the server.
  assert.deepStrictEqual(await ok('GET', '/capture'), { ready: false });

  // Only an owner or admin can change it.
  t.token = t.cashier;
  await fails(403, 'PATCH', '/business/me', { advancedMode: false });
  t.token = t.owner;
  assert.strictEqual((await ok('GET', '/business/me')).advancedMode, true);
});

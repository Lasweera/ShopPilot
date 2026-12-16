// An app older than MIN_APP_VERSION is told to update; other callers are not affected.
const { minimumAppVersion } = require('../../dist/common/app-version');
const run = (min, headers) => {
  let answer = 'passed';
  minimumAppVersion(min)({ headers }, { status: (c) => ({ json: (b) => { answer = [c, b.code]; } }) }, () => {});
  return answer;
};
require('./harness')('s33', async (t, assert) => {
  assert.strictEqual(run(undefined, { 'x-device-id': 'd' }), 'passed');
  assert.strictEqual(run('0.4.0', {}), 'passed');
  assert.strictEqual(run('0.4.0', { 'x-device-id': 'd', 'x-app-version': '0.4.0' }), 'passed');
  assert.strictEqual(run('0.4.0', { 'x-device-id': 'd', 'x-app-version': '0.10.0' }), 'passed');
  assert.deepStrictEqual(run('0.4.0', { 'x-device-id': 'd', 'x-app-version': '0.3.9' }), [426, 'UPDATE_REQUIRED']);
  assert.deepStrictEqual(run('0.4.0', { 'x-device-id': 'd' }), [426, 'UPDATE_REQUIRED']);
});

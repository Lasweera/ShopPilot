// Runs every end-to-end test in turn, each against its own throwaway database.
const { spawnSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const only = process.argv.slice(2);
const files = fs.readdirSync(__dirname).filter((f) => /^s\d+\.js$/.test(f) && (!only.length || only.some((o) => f.includes(o)))).sort();
let failed = 0;
for (const f of files) {
  const r = spawnSync('node', [path.join(__dirname, f)], { cwd: path.join(__dirname, '..', '..'), encoding: 'utf8', timeout: 180000, env: { ...process.env, NODE_ENV: process.env.NODE_ENV || 'test' } });
  const ok = r.status === 0 && /ALL PASSED/.test(r.stdout);
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${f}`);
  if (!ok) {
    failed++;
    console.log((r.stdout + r.stderr).split('\n').filter((l) => /Error|expected|actual|at .*test/.test(l)).slice(0, 12).join('\n'));
  }
}
console.log(failed ? `\n${failed} of ${files.length} failed` : `\nAll ${files.length} passed`);
process.exit(failed ? 1 : 0);

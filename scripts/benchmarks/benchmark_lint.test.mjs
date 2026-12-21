import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const driver = fileURLToPath(new URL('./benchmark_lint.mjs', import.meta.url));
const binary = process.env.LINT_BINARY || '_build/default/bin/main.exe';
const run = (...args) => spawnSync(process.execPath, [driver, '--binary', binary, ...args],
  { encoding: 'utf8' });

test('help lists the available suites', () => {
  const result = run('--help');
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /control-flow/);
});

test('invalid comparison and sampling options fail before measurement', () => {
  for (const args of [['--compare', ''], ['--samples', '0'], ['--timeout', '0'], ['--suite', 'unknown']]) {
    const result = run(...args);
    assert.equal(result.status, 1);
    assert.match(result.stderr, /Usage:/);
    assert.equal(result.stdout, '');
  }
});

const shellFixture = { skip: process.platform === 'win32' && 'requires an executable shell script' };

function stubCLI(t, response, listing = 'no-duplicate-condition (enabled)') {
  const root = mkdtempSync(join(tmpdir(), 'lint-invalid-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const stub = join(root, 'lint');
  writeFileSync(stub, `#!/bin/sh
if [ "$1" = "--list-rules" ]; then
  echo '${listing}'
  exit 0
fi
${response}
`, { mode: 0o755 });
  return stub;
}

function rejected(before, after, reason) {
  const result = spawnSync(process.execPath, [driver, '--binary', before, '--compare', after], { encoding: 'utf8' });
  assert.equal(result.status, 1);
  assert.match(result.stderr, reason);
  assert.equal(result.stdout, '');
}

test('matching failures and empty runs cannot become baseline samples', shellFixture, t => {
  for (const [response, reason] of [
    ['echo "parse failure"; exit 2', /parse failure/],
    ['kill -TERM $$', /SIGTERM/],
    [`echo '{"checkedFileCount":0,"exitCode":1,"diagnostics":[]}'; exit 1`, /unexpected report/],
  ]) {
    const stub = stubCLI(t, response);
    rejected(stub, stub, reason);
  }
});

test('comparison rejects different rule inventories and changed messages', shellFixture, t => {
  const finding = message => stubCLI(t, `echo '${JSON.stringify({
    checkedFileCount: 1, exitCode: 1, errors: [], warnings: [],
    diagnostics: [{ rule: 'no-duplicate-condition', message }],
  })}'; exit 1`);
  const before = finding('original');
  const disabled = stubCLI(t, 'exit 2', 'no-duplicate-condition (disabled)');
  rejected(before, disabled, /inventories differ/);
  rejected(disabled, disabled, /No default rules/);
  rejected(before, finding('changed'), /CLI output changed/);
});

test('omitting --compare runs a single binary and reports the even-sample median', () => {
  const result = run('--suite', 'control-flow', '--samples', '2');
  assert.equal(result.status, 0, result.stderr);
  const { binaries, workloads } = JSON.parse(result.stdout);
  assert.equal(binaries.length, 1);
  assert.ok(workloads.some(row => row.name === 'duplicate-override' && !row.findings.length));
  assert.ok(workloads.some(row => row.name === 'duplicate-positive' && row.findings.length === 1));
  assert.ok(workloads.every(row => !row.name.startsWith('project')));
  for (const { samplesMs, medianMs } of workloads) {
    const [[first, second]] = samplesMs;
    assert.deepEqual(medianMs, [(first + second) / 2]);
  }
});

test('a self-comparison runs every workload and checks both binaries', () => {
  const result = run('--compare', binary, '--samples', '1');
  assert.equal(result.status, 0, result.stderr);
  const { binaries, workloads } = JSON.parse(result.stdout);
  assert.equal(binaries.length, 2);
  assert.equal(binaries[0].sha256, binaries[1].sha256);
  for (const row of workloads) {
    assert.deepEqual(row.samplesMs.map(samples => samples.length), [1, 1]);
    assert.deepEqual(row.medianMs, row.samplesMs.map(([sample]) => sample));
  }
  const cases = name => workloads.filter(row => row.name === name);
  for (const name of ['explicit', 'project', 'project-off']) {
    assert.deepEqual(cases(name).map(row => row.files), [4, 8, 16]);
    for (const row of cases(name)) {
      const targets = row.args.filter(arg => arg.endsWith('.res'));
      assert.equal(targets.length, name === 'explicit' ? row.files : 0);
      assert.equal(row.args.includes('--project'), name !== 'explicit');
    }
  }
  assert.deepEqual(cases('chain-unrelated').map(row => row.size), [16, 64, 120]);
  for (const row of cases('chain-unrelated')) {
    assert.ok(row.args.includes('no-duplicate-condition'));
    assert.deepEqual(row.args.slice(-3, -1), ['--enable-rule', 'no-console']);
  }
});

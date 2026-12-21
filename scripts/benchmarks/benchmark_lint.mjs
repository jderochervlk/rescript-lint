#!/usr/bin/env node
import { execFileSync, spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { cpus, release, tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { parseArgs } from 'node:util';
import { workloadGroups } from './lint_workloads.mjs';

const usage = `Usage: node scripts/benchmarks/benchmark_lint.mjs --binary PATH [--compare PATH]
  --suite NAME   ${Object.keys(workloadGroups).join(', ')} (default: all)
  --samples N    timed runs per case after one warm-up (default: 5, maximum: 25)
  --timeout MS   timeout per CLI invocation (default: 5000, maximum: 30000)`;

function options() {
  const { values } = parseArgs({ options: {
    binary: { type: 'string' }, compare: { type: 'string' },
    suite: { type: 'string', default: 'all' },
    samples: { type: 'string', default: '5' }, timeout: { type: 'string', default: '5000' },
    help: { type: 'boolean' },
  } });
  if (values.help) return null;
  const samples = Number(values.samples);
  const timeout = Number(values.timeout);
  if (!values.binary || values.compare === '' ||
      (values.suite !== 'all' && !Object.hasOwn(workloadGroups, values.suite))
    || !Number.isInteger(samples) || samples < 1 || samples > 25
    || !Number.isInteger(timeout) || timeout < 100 || timeout > 30_000) {
    throw new Error(usage);
  }
  const paths = values.compare === undefined ? [values.binary] : [values.binary, values.compare];
  const binaries = paths.map(file => ({
    path: resolve(file), sha256: createHash('sha256').update(readFileSync(file)).digest('hex'),
  }));
  return { suite: values.suite, samples, timeout, binaries };
}

function fixture(root, { name, size, files, config, args = [], expected = [] }, count) {
  const cwd = join(root, `${name}-${size}`);
  mkdirSync(join(cwd, 'src'), { recursive: true });
  const paths = files.map((text, index) => {
    const path = `src/Example${index}.res`;
    writeFileSync(join(cwd, path), text);
    return path;
  });
  writeFileSync(join(cwd, 'rescript.json'), JSON.stringify({ sources: ['src'] }));
  writeFileSync(join(cwd, 'lint.json'), JSON.stringify(config ?? {}));
  return {
    cwd, expected, samples: Array.from({ length: count }, () => []),
    info: { name, size, config, bytes: files.reduce((n, text) => n + Buffer.byteLength(text), 0),
      files: files.length, args: ['--format', 'json', '--config', 'lint.json', ...args,
        ...(args.includes('--project') ? [] : paths)] },
  };
}

function measure(test, binary, timeout) {
  const start = process.hrtime.bigint();
  const result = spawnSync(binary.path, test.info.args, {
    cwd: test.cwd, encoding: 'utf8', timeout, maxBuffer: 8 * 1024 * 1024,
  });
  const ms = Number(process.hrtime.bigint() - start) / 1e6;
  const label = `${test.info.name}-${test.info.size} (${binary.path})`;
  const expectedStatus = test.expected.length ? 1 : 0;
  if (result.error || result.signal || result.stderr || result.status !== expectedStatus) {
    throw new Error(`${label}: ${result.error?.message ?? result.signal ?? result.status} ${(result.stderr || result.stdout || '').slice(0, 500)}`);
  }
  const report = JSON.parse(result.stdout);
  const rules = report.diagnostics.map(d => d.rule);
  if (report.checkedFileCount !== test.info.files || report.exitCode !== result.status ||
      report.errors.length || report.warnings.length || JSON.stringify(rules) !== JSON.stringify(test.expected)) {
    throw new Error(`${label}: unexpected report: ${result.stdout.slice(0, 500)}`);
  }
  test.reference ??= result.stdout;
  if (test.reference !== result.stdout) throw new Error(`${label}: CLI output changed`);
  return ms;
}

function median(samples) {
  const sorted = samples.toSorted((a, b) => a - b);
  const mid = Math.floor(sorted.length / 2);
  return sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

function benchmark({ suite, binaries, samples, timeout }) {
  const root = mkdtempSync(join(tmpdir(), 'lint-benchmark-'));
  try {
    const listings = binaries.map(binary =>
      execFileSync(binary.path, ['--list-rules'], { cwd: root, encoding: 'utf8', timeout }));
    if (listings.some(list => list !== listings[0])) throw new Error('Rule inventories differ');
    const defaults = [...listings[0].matchAll(/^(\S+) \(enabled\)\r?$/gm)].map(match => match[1]);
    if (!defaults.length) throw new Error('No default rules found');
    const allOff = defaults.flatMap(id => ['--disable-rule', id]);
    const tests = Object.entries(workloadGroups)
      .filter(([name]) => suite === 'all' || suite === name)
      .flatMap(([, generate]) => generate(allOff))
      .map(spec => fixture(root, spec, binaries.length));
    for (let round = 0; round <= samples; round++) {
      for (let i = 0; i < tests.length; i++) {
        const test = tests[(i + round) % tests.length];
        for (let j = 0; j < binaries.length; j++) {
          const index = (j + round) % binaries.length;
          const ms = measure(test, binaries[index], timeout);
          if (round > 0) test.samples[index].push(ms);
        }
      }
    }
    return {
      platform: process.platform, os: release(), arch: process.arch, cpu: cpus()[0]?.model,
      node: process.version, binaries, suite, warmups: 1, samples, timeout,
      workloads: tests.map(test => ({
        ...test.info, findings: test.expected, medianMs: test.samples.map(median), samplesMs: test.samples,
      })),
    };
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}

try {
  const config = options();
  console.log(config ? JSON.stringify(benchmark(config), null, 2) : usage);
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}

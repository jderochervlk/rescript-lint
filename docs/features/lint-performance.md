# CLI benchmarks and control-flow performance

Created: 2026-12-21
Last updated: 2026-12-21
Status: Partially implemented
Issue: [#73](https://github.com/jderochervlk/rescript-lint/issues/73)
Remaining work: [lint performance plan](../plans/lint-performance.md)

## Running a comparison

Build each revision with `opam exec -- dune build --profile release @install`.
Copy `_build/default/bin/main.exe` to a distinct location outside `_build`
before switching revisions. Keep those copies unchanged during measurement.
Record each Git revision and `opam exec -- ocamlc -version` with the report.

```sh
node scripts/benchmarks/benchmark_lint.mjs --binary "$BEFORE" --compare "$AFTER" --suite control-flow
```

Use Node 24 or newer. Omit `--compare` for a single binary, or omit `--suite`
to run all nine [workload families](../../scripts/benchmarks/lint_workloads.mjs).
`--help` lists names and bounds. The synthetic programs exercise the parser
and linter, not the ReScript type checker. They include all-off, unrelated
rule, positive finding, per-file override and multi-file project cases.
Project cases use `--project .` without positional paths to exercise target
discovery. The explicit-file control passes the same files individually.
Repeated-edge recursion is capped at 18 functions to bound the old search.

The [driver](../../scripts/benchmarks/benchmark_lint.mjs) generates temporary
fixtures and uses identical paths for both binaries. It checks rule inventories,
exit codes, checked file counts, expected rule IDs, errors, warnings and stderr.
Every run must reproduce the first JSON output for that case byte for byte.
A mismatch or timeout fails the run rather than contributing a fast sample.
The default is one warm-up and five measured runs per binary and case, with
rotating order. Each sample includes process startup. `samplesMs` and
`medianMs` follow the order of `binaries` in the JSON output.

Use measurements to compare scaling, not as pass/fail timing thresholds.
Keep concurrent builds and other heavy workloads out of measurements.
These numbers do not measure [editor latency](../editor/LSP_PERFORMANCE.md).

## Control-flow checks

The linter uses each file's resolved configuration to select the four
[control-flow checks](../rules/RULES.md) before traversal. If none is enabled,
it skips that pass, not parsing, suppression audits or other checks. Calling
`Control_flow_rules.check` directly without `enabled` still selects all four.

When either branch rule needs a chain, the visitor supplies the whole chain
once. It still visits each condition and body for constant checks and nested
chains. `no-duplicate-condition` indexes normalized stable conditions, paired
with the normalized pattern for switch guards. An unstable test or unguarded
case clears the history for all patterns. Set membership replaces repeated
prefix comparisons. The pass keeps the first finding per rule and byte range,
in source order, including distinct rules at the same location.

## Validation

The raw dispatch regression failed before the fix: even with all four rules
disabled, all four produced findings. A traversal test counts exactly two
chains for an outer constrained two-arm chain and an independent 120-arm
chain nested in its body. It does not rely on elapsed time.

### First release comparison (2026-12-21)

On Linux x64 (7.2.9-1-MANJARO, Intel Core Ultra 7 355, OCaml 5.5.0,
Node 24.16.0), built `--profile release @install` before and after the
control-flow change. Baseline `24ac438` had the same tree as `e32fd2c`
(the merged plan). The candidate used the sources committed in `783e880`;
the benchmark driver is in `5560aaa`.
Frozen executable SHA-256:

- Before: `fc3509ff2681aa900012ad8141eba8c4df0be029b52b2e479ce87ea4e575c26f`
- After: `bfd0f39a0fedde8994a5e0af5282cf8cc0949dcaeab3467cb9acd9fcda38aae6`

`node scripts/benchmarks/benchmark_lint.mjs --binary "$BEFORE" --compare "$AFTER"`
passed all 78 cases across nine suites. Selected medians in milliseconds
(one warm-up, five samples each, no concurrent builds):

| Case | Size | Before | After |
| --- | ---: | ---: | ---: |
| Stable conditions | 16 | 25.4 | 24.6 |
| Stable conditions | 64 | 52.4 | 25.8 |
| Stable conditions | 120 | 131.0 | 24.2 |
| Same-width calls | 120 | 26.9 | 24.2 |
| Stable conditions, duplicate rule off | 120 | 129.5 | 25.0 |
| Stable conditions, only `no-console` on | 120 | 132.4 | 24.5 |
| Switch guards | 120 | 132.0 | 24.8 |

Separate comparisons found identical CLI JSON and exit codes for 70 generated
functions across all 16 rule combinations, and identical `lsp --stdio`
open/change responses with the duplicate rule on and off. CLI checks also
matched for Unicode, parse errors, tied ranges, active suppressions and unused
directives with all rules disabled.

`opam exec -- dune exec test/control_flow_rules_test.exe`,
`opam exec -- dune exec test/no_duplicate_condition_test.exe`,
`opam exec -- dune exec test/no_identical_branches_test.exe` and
`opam exec -- dune exec test/no_redundant_mutual_recursion_test.exe` passed.
`make check` passed with no OCaml lint findings. `make coverage` passed
(96.61% overall, 96.67% control-flow pass, 95.81% shared control-flow
helpers, 100% for both branch rules, measured in execution points).
`node scripts/examples/audit-rule-examples.mjs "$AFTER" "$FIXTURE_PROJECT"`
passed all 264 compiler examples using the [pinned fixture](../rules/README.md#compiler-audit).
Invalid options, a failing CLI, a timed-out CLI and deliberately differing
output were rejected by the benchmark driver.

The benchmark tests run separately from the Dune suite. On Linux the
following passed six tests with 100% line and function coverage and 98.91%
branch coverage for the two benchmark modules. The shell-based failure
fixtures are skipped on Windows.

```sh
LINT_BINARY="$AFTER" node --test --experimental-test-coverage \
  --test-coverage-include='scripts/benchmarks/benchmark_lint.mjs' \
  --test-coverage-include='scripts/benchmarks/lint_workloads.mjs' \
  --test-coverage-lines=90 --test-coverage-branches=90 --test-coverage-functions=90 \
  scripts/benchmarks/benchmark_lint.test.mjs
```

# Reduce unnecessary lint work and repeated analysis

Created: 2026-12-21
Last updated: 2026-12-21
Status: In progress
Issue: [#73](https://github.com/jderochervlk/rescript-lint/issues/73)
Feature documentation: [CLI benchmarks and control-flow analysis](../features/lint-performance.md)

## Problem and intended outcome

Enabling one rule can run every check in its group. The linter then pays to
build, sort and deduplicate findings it discards. Other checks repeatedly
visit the same expressions, graph nodes or files even when correctly enabled.
The goal is to skip unnecessary work and improve scaling **without changing
what users see**. Start with default control-flow checks, recursion and
unused semantic walks. Use one tracker and small, independently reviewable PRs.

## Scope and non-goals

Cover the nine workloads below, including CLI batches and the shared lint
path used by the editor. [PR #72](https://github.com/jderochervlk/rescript-lint/pull/72)
addresses the disabled duplicate-prop scan separately. Keep its regression
coverage; do not count it as new work here.

Do not change rule contracts or defaults, skip required parsing or validation,
weaken checks, change vendored code, add dependencies, or introduce persistent
caches, editor scheduling or incremental parsing. Assess suppression processing
separately if profiling warrants it.

## Investigation baseline (2026-12-21)

These are **comparisons between synthetic workloads on the same revision**,
not measured savings. The investigation used the existing CLI on
[`20d91d1`](https://github.com/jderochervlk/rescript-lint/commit/20d91d1ec00526972c1948ba6f79e09f3c769e87)
(#72), binary SHA-256 `5edd7ebe2aa96403cd2fa365c3a3ee90ee080edfa58f791e121d7f1daed54350`.
Each case used fresh `--format json` processes, one warm-up and five timed
runs in rotating order. Medians include startup. Timed inputs exited 0 with
no diagnostics, errors or stderr. No LSP session was timed. Reproduce the
shapes below with frozen release binaries before making performance claims.

| Area | Matched workload and configuration | Median ms |
| --- | --- | ---: |
| P1 Control flow | 120 distinct `else if` conditions: `eqx(1000)` vs `x == 1000`, increasing literals; `no-duplicate-condition` off | 25.3 vs 132.0 |
| P1 Recursion | 18 functions, one vs two edges to the next function; only `no-self-compare` added | 25.3 vs 72.4 |
| P1 Semantic walks | 1,600 types across 16 modules vs concentrated in one; all defaults disabled | 39.4 vs 103.5 |
| P2 Accessibility | 1,600 sibling `<aside />` vs `<input />`; only `jsx-a11y/alt-text` added | 29.9 vs 199.6 |
| P2 React DOM | 3,000 sibling `<footer />` vs `<button />`; only `react/no-children-prop` added | 23.7 vs 90.1 |
| P2 Test events | 2,000 unique `Widget.test` vs `Vitest.test` registrations; only `test/no-focused-tests` added | 41.9 vs 106.3 |
| P3 React semantics | 4,400 constants inside one function; defaults vs adding `react/no-unstable-nested-components` | 28.3 vs 49.6 |
| P3 Blank lines | 2,400 multiline functions with whitespace vs equal-width comments; `blank-lines` off | 52.4 vs 71.8 |
| P2 Project batches | Same 16 files, four bindings each; explicit files vs `--project` | 53.8 vs 132.6 |

Scope width does not isolate the cost of an individual walk. Project mode
does extra required work. Neither difference is entirely recoverable. The
recursion risk comes from repeatedly searching shared paths, not a timing
extrapolation. Keep the old implementation's recursion probes bounded.

## Approach and decisions

- Use the effective per-file settings resolved in [the linter](../../lib/engine/linter.ml).
  Select inspectors **before** expensive inputs or findings are built in
  [dispatch](../../lib/engine/rule_checks.ml) and the relevant passes. Keep
  shared analysis when any active consumer needs it, full-pass defaults for
  direct callers, and final filtering as a defensive boundary.
- Keep rule-specific decisions in rule modules. Reuse existing traversals.
  Do not merge the banned-API and project walks: they use different bindings.
  All-off configurations must still honor parse errors, project and adapter
  contracts, and suppression audits.
- Measure disabled work separately from the cost of an enabled algorithm.
  Prefer deterministic assertions about visits and outputs to timing gates.
  Land the selection changes before optimizing each enabled path.

## Implementation steps

### 1. Establish reproducible baselines

- [x] Add a bounded CLI benchmark under `scripts/benchmarks/` with deterministic
  generators for the table. Include small, medium and large sizes, default,
  all-off, unrelated-rule-only and positive controls, plus file overrides.
  Use `--jsx-runtime react-dom` or `--test-framework rescript-vitest-3` where
  required. Limit runtime and report timeouts, never discard slow samples.
- [x] Freeze a release binary per revision outside `_build`. Record commit,
  digest, OS, CPU, compiler, command, input sizes, warm-ups, samples, medians
  and exit/output checks. Use identical fixtures and paths on both revisions
  without concurrent builds.
- [ ] Supplement the synthetic project with a representative multi-file project and
  compare editor latency separately using the [existing LSP method](../editor/LSP_PERFORMANCE.md).

### 2. Eliminate disabled work, then bound enabled work

Each line is a separate review unit. Confirm the expensive path is not
entered with only an unrelated rule enabled. For the enabled case:

- [x] **Control flow:** In [the control-flow pass](../../lib/engine/passes/control_flow_rules.ml)
  and [duplicate conditions](../../lib/rules/correctness/no_duplicate_condition.ml),
  inspect each maximal chain once, normalize stable conditions once and
  avoid rebuilding switch guard prefixes. Preserve effectful resets, pattern
  boundaries, nested independent chains and later-occurrence reporting.
- [ ] **Recursion:** Gate [recursion inspectors](../../lib/engine/passes/semantic_recursion.ml)
  individually. Skip singleton mutual checks. Deduplicate edges and check
  [mutual reachability](../../lib/rules/style/no_redundant_mutual_recursion.ml)
  with forward and reverse searches from one node, each with a shared visited
  set. Count visits on diamonds, repeated edges, cycles and disconnected groups.
- [ ] **Semantic walks:** Skip [project references](../../lib/engine/passes/project_rules.ml)
  unless restrictions or deprecations need them. Pass only enabled rules to
  [banned APIs](../../lib/unsafe_apis/banned_api.ml); skip an empty walk.
  In [semantic export construction](../../lib/semantic/semantic_walk.ml),
  look up newly declared names instead of filtering accumulated maps. Check
  aliases, prior types, constructors, primitives, constraints and shadowing.
- [ ] **Accessibility:** Select [JSX inspectors](../../lib/engine/passes/jsx_rules.ml)
  before label or visibility searches. Index associations and track ancestry
  when needed. Test alt-text alone, nested and external labels, hidden
  ancestors, dynamic values and spreads.
- [ ] **React DOM:** In [the DOM pass](../../lib/engine/passes/react_dom_rules.ml),
  skip inactive element checks and avoid collection and shadowing walks when
  both key rules are off. Replace growing-list deduplication as in the
  control-flow pass, retaining the DOM pass's equality, first occurrence
  and same-range findings from other rules.
- [ ] **Test events:** In [test rules](../../lib/engine/passes/test_rules.ml),
  collect only needed reporter inputs. Index assertions by owner and titles
  and hooks by suite. Check nested suites, named callbacks, conditional
  assertions, hook order and focused-test-only selection.
- [ ] **React semantics:** Skip stable-hook and global preparation when
  exhaustive dependencies are off. Replace [linear scope lookup](../../lib/react/react_semantic_support.ml)
  without losing expression identity. Check wrappers, named callbacks and
  declaration scopes, including later shadowing.
- [ ] **Blank lines:** Skip [the pass](../../lib/rules/style/blank_lines.ml)
  when disabled. Use ordered comment ranges rather than scanning all comments
  per boundary. Compare exact edits for nested declarations, trailing
  comments, CRLF and Unicode.

### 3. Reuse project preparation safely

- [ ] Derive lexical contexts and final scope from one set of structure
  steps in [project signatures](../../lib/project/project_signatures.ml).
  Measure origin lookups before indexing them; retain precedence.
- [ ] Reuse [prepared metadata](../../lib/project/project_context.mli) only
  within one read-only CLI batch and only for equivalent snapshots. Keep
  enabled rules, entry status, thresholds and relevant errors per file.
  Rebuild on changed overlays, files, exclusions, interfaces, dependencies,
  namespaces, provenance requirements or preparation options. If equivalence
  cannot be established, prepare again. No reuse across fix writes or sessions.
- [ ] Extend [preparation tests](../../test/project/project_preparation_test.ml)
  and [index tests](../../test/engine/lint_index_test.ml) with parity and
  preparation counts, including invalid overlays and changed dependencies.
  Compare one target and all targets at 8 and 16 files before scaling up.

## Validation and completion

**Planning checks (2026-12-21):** `make check` passed on `17de784` with
only the plan and index/backlog links changed (493 OCaml sources, zero lint
findings). A relative-link check found all 60 targets across the three
documents. The investigation measurements above were not rerun for this
documentation change. Coverage and packaging checks are not applicable yet.

**First implementation (2026-12-21):** Started from `1ca15cb` (#72) plus
the plan in #74. The [benchmark and control-flow record](../features/lint-performance.md)
describes the frozen release comparison, per-file rule selection and
single-chain traversal. The remaining eight workload families have synthetic
fixtures, not fixes. No editor performance improvement is claimed.

For each implementation PR:

1. Add a failing regression first. Check raw pre-filter findings or visit
   counts as well as public results. Compare diagnostics, order, ranges,
   messages, fixes, suppressions, error paths and exit codes. Exercise CLI,
   overrides and LSP where applicable.
2. Run the affected Dune executables, starting with
   `opam exec -- dune exec test/no_duplicate_condition_test.exe` and
   `opam exec -- dune exec test/no_redundant_mutual_recursion_test.exe` for
   the first two areas. Run `make check` and `make coverage` with the pinned
   tools. Keep existing thresholds and follow [CONTRIBUTING.md](../../CONTRIBUTING.md)
   for affected packaging and compiler-example checks.
3. Run `opam exec -- dune build --profile release @install`, freeze the
   binary and repeat the matched workloads. Report scaling, operation counts
   and output parity. For editor claims, run
   `opam exec -- dune build scripts/benchmarks/benchmark_lsp.exe` and
   `_build/default/scripts/benchmarks/benchmark_lsp.exe /absolute/path/to/frozen/release/binary`.
   Keep the [editor acceptance roadmap](editor-acceptance-roadmap.md) separate.
4. Link results and the PR from #73. Update this plan and the relevant
   [feature documentation](../features/README.md) as work lands. Close the
   tracker only when every item has evidence or a documented disposition.

## Open questions and remaining work

Before batch reuse, agree on snapshot ownership and how to prove equivalence
without masking filesystem changes. Defer watch and editor cache lifetimes
until invalidation has a separate design. Next, isolate recursion inspection
and bound the reachability search, then tackle unused semantic walks.

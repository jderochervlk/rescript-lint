# Recover missed React hook dependencies

Created: 2026-12-20
Last updated: 2026-12-21
Status: In progress (#65 implemented; #64 in progress)
Issues: [#65 JSX prop shorthand](https://github.com/jderochervlk/rescript-lint/issues/65), [#64 unresolved open](https://github.com/jderochervlk/rescript-lint/issues/64)
Feature documentation: [React hook dependency captures](../features/react-exhaustive-deps-missed-captures.md)

## Problem and intended outcome

These were the only two open GitHub issues on 2026-12-20. Both report false
negatives in `react/exhaustive-deps` on `0.1.0-alpha.22`. Each example should
produce one finding at the hook call naming the omitted parameter. Supplying
that dependency should clear the finding.

| Issue | Missed before the fix | Control that reported before the fix |
| --- | --- | --- |
| #65 | `React.useMemo0(() => <Preview caption />)` | Writing `caption={caption}` reports `caption`. |
| #64 | `React.useMemo1(() => renderItem(), [])` after `open ReactNative` | Removing the open or opening a known empty module reports `renderItem`. |

## Scope and non-goals

Fix callback capture and hook recognition for this rule only. Preserve its
opt-in setting, supported hooks, dependency coverage, stable-value exclusions
and diagnostic format. Do not change the parser, general name resolution,
other rules, packaging or releases.

## Approach and decisions

2026-12-20: Start with #65 on `9e790f45`: it is independent of module
resolution. Leave #64 to a separate change so its shadowing tradeoff can be
reviewed independently.

### #65: Collect shorthand references in the existing callback walk

The parser visits only a name location for `JSXPropPunning`, not an identifier
expression. `Jsx_model.of_expression` already represents these props with
`value = None`. In `React_exhaustive_deps.captured`, pass their names through
the same inner/outer binding identity and stability checks as ordinary reads,
with an empty field path. Use the scope at the JSX element, not just the hook
scope. Leave explicit values, children and spreads to normal expression
traversal. Do not treat tag names or explicit prop labels as reads.

### #65 review: Preserve named callback scopes (2026-12-20)

[PR #67](https://github.com/jderochervlk/rescript-lint/pull/67) review found
that a module-level callback could appear to capture a same-named component
parameter. Resolve each callback alias and walk the callback body in its own
lexical scope using the existing expression scope map. Keep the hook's scope
for comparing binding identities and resolving dependencies. Apply this to
both shorthand and explicit reads without changing hook recognition.

- [x] Reproduce the false positive, then cover module and render-local
  shadowing, a rebound callback alias target, and missing/covered reactive
  captures. Verify both JSX spellings with the CLI.
- [x] Update the rule and feature documentation. Run the focused rule tests,
  `make check` and `make coverage` before updating the PR.

### #64: Recover qualified hooks without trusting arbitrary names

`Semantic_model.open_path` returns an unknown scope for an unresolved module.
The parameter declared afterward is still visible, but `canonical` can no
longer resolve `React.useMemo1`, so `inspect_dependencies` skips the callback.
Changing all unknown opens to no-ops would make earlier bindings look certain
across unrelated rules.

Prefer normal semantic resolution. For this rule only, retain evidence from
the existing scope walk that an unresolved open obscured the built-in React
module. In that case, recognize direct `React.<supported hook>` calls using
the existing hook list. A known shadow before or after the open must win.
Neither an opaque scope alone nor a matching name is sufficient. Do not guess
bare names, unresolved aliases or bindings lost inside a callback. Apply the
same recognition policy to stable setters and refs to avoid new false positives.

### #64 decision (2026-12-21)

Prefer the direct React hook diagnostic requested by #64 over silence when
the only uncertainty is an unresolved `open`. A missing signature could hide
a conflicting export; document this assumption. Retain the previous module
bindings as evidence separate from ordinary resolution. Use it only when a
direct `React` member is unavailable, the previous binding was the built-in
React adapter and no visible replacement exists. Keep that evidence local to
the lexical scope. Do not restore values, infer aliases, or treat an unknown
`include` as an open. Use the same helper for dependency and stable hooks.

## Implementation steps

- [x] Recheck #65 on current `main` (`9e790f45`). The original CLI example
  exited 0 and the explicit prop reported `caption` at 7:26 (exit 1).
- [x] Recheck #64 before implementing it.
- [ ] Add its regression to
  `test/rules/correctness/react_exhaustive_deps_test.ml`.
- [x] Implement #65 in `lib/rules/correctness/react_exhaustive_deps.ml`.
  Compare shorthand and explicit props on self-closing and paired tags.
  Cover repeated reads (one name), `useMemo1` with `[caption]`, callback-local
  shadowing, and a prop whose explicit value has a different name.
- [ ] Confirm the #64 decision below. Trace React visibility through
  `React_semantic_support.expressions` and the existing semantic walk. Implement
  the narrow recovery without another AST traversal.
- [ ] Test #64 with `ReactNative`, an arbitrary missing module, a known empty
  module, no open, and `[renderItem]`. Check local and opened React shadows,
  aliases, stable setters/refs, and a combined shorthand-after-open example.
- [x] Update the [rule reference](../rules/react/exhaustive-deps.md) and
  feature documentation for #65.
- [ ] Update both references when #64 is implemented.
  Preserve this planning record on completion. Link each issue to its fix
  and validation evidence; close only when its fix lands.

## Validation

**Planning evidence (2026-12-20):** The GitHub API listed two open issues and
one unrelated version PR. GitHub `main` (`9e790f45`) was 16 commits ahead of
the local checkout (`f3146cf`). The comparison includes semantic traversal
changes but no edit to the rule. Only the local checkout was executed.

`OPAMSAFE=1 opam exec -- dune build bin/main.exe` passed. With each issue's
source saved as `Example.res`, ran:

```sh
_build/default/bin/main.exe --jsx-runtime react-dom --enable-rule react/exhaustive-deps Example.res
```

Both originals and #64 with an arbitrary missing module exited 0 with no
finding. All three reporting controls in the table exited 1 with the expected
name.

Verified the plan links against the open issue list and the local documentation
links against the checkout. `OPAMSAFE=1 make check` passed build, formatting,
lint and the existing exhaustive-deps tests, but the full suite was blocked:
`test/integration/config_once_cli.sh` could not create its `config.json` FIFO
(`mkfifo: Read-only file system`). Retrying with `TMPDIR="$DELTA_SCRATCH_DIR"`
did not clear the failure. No fixtures were changed.

**#65 (2026-12-20):** The new regression failed before the fix. The original
and explicit examples now report the same diagnostic and the covered example
is clean. See [validation results](../features/react-exhaustive-deps-missed-captures.md#validation).

**#65 review (2026-12-20):** Confirmed the false positive at 11:17 for
shorthand and explicit props on `d1098ed`. Both are now clean in the CLI
and LSP. All 50 focused cases pass. See the
[review checks](../features/react-exhaustive-deps-missed-captures.md#named-callback-review-2026-12-20).

**#64 still to run:** Repeat the CLI command for the original (exit 1, one
correct finding) and covered variant (exit 0). Run
`opam exec -- dune exec test/react_exhaustive_deps_test.exe`, `make check`
and `make coverage` with the pinned coverage tools.

## Open questions and remaining work

The choice for #64 is recorded above. On `9eb639a` the CLI command above
exited 0 for both `open ReactNative` and `open Missing`, and reported
`renderItem` (exit 1) without an open or with a known empty module.
Verify the correction on this branch and consolidate this plan into the
feature document once both fixes are complete.

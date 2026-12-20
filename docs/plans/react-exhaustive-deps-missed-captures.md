# Recover missed React hook dependencies

Created: 2026-12-20
Last updated: 2026-12-20
Status: In progress (#65 only; #64 deferred)
Issues: [#65 JSX prop shorthand](https://github.com/jderochervlk/rescript-lint/issues/65), [#64 unresolved open](https://github.com/jderochervlk/rescript-lint/issues/64)
Feature documentation: pending; see the [existing stability contract](../features/stable-module-function-aliases.md)

## Problem and intended outcome

These were the only two open GitHub issues on 2026-12-20. Both report false
negatives in `react/exhaustive-deps` on `0.1.0-alpha.22`. Each example should
produce one finding at the hook call naming the omitted parameter. Supplying
that dependency should clear the finding.

| Issue | Missed today | Control that reports today |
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

## Implementation steps

- [ ] Recheck both issue snippets on current `main`. Add failing regressions
  in `test/rules/correctness/react_exhaustive_deps_test.ml`. Assert the missing
  names and hook locations, not just finding counts.
- [ ] Implement #65 in `lib/rules/correctness/react_exhaustive_deps.ml`.
  Compare shorthand and explicit props on self-closing and paired tags.
  Cover repeated reads (one name), `useMemo1` with `[caption]`, callback-local
  shadowing, and a prop whose explicit value has a different name.
- [ ] Confirm the #64 decision below. Trace React visibility through
  `React_semantic_support.expressions` and the existing semantic walk. Implement
  the narrow recovery without another AST traversal.
- [ ] Test #64 with `ReactNative`, an arbitrary missing module, a known empty
  module, no open, and `[renderItem]`. Check local and opened React shadows,
  aliases, stable setters/refs, and a combined shorthand-after-open example.
- [ ] Update `docs/rules/react/exhaustive-deps.md` on current `main` and
  [feature documentation](../features/README.md) with each delivered change.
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

**Implementation checks still to run:** Repeat the CLI command for both
originals (exit 1, one correct finding each) and covered variants (exit 0).
Run `opam exec -- dune exec test/react_exhaustive_deps_test.exe` after each
change, then `make check` and `make coverage` with the pinned coverage tools.
Record results separately from the planning baseline.

## Open questions and remaining work

For #64, an unknown module could itself export a different `React`. Confirm
the proposed preference for reporting direct qualified hooks in that ambiguous
case, provided no known shadow exists. If that risk is unacceptable, require
module signature information instead; this would leave the standalone example
unresolved. This decision does not block #65.

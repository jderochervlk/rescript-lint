# React hook dependency captures

Created: 2026-12-20
Last updated: 2026-12-21
Status: Implemented
Issues: [#65 JSX prop shorthand](https://github.com/jderochervlk/rescript-lint/issues/65), [#64 unresolved open](https://github.com/jderochervlk/rescript-lint/issues/64)

## JSX prop shorthand

In a supported hook callback, `<Preview caption />` reads the same binding as
`<Preview caption={caption} />`. The opt-in `react/exhaustive-deps` rule
reports a missing `caption` once at the hook call, even if the callback reads
it repeatedly. For `<Preview caption={title} />`, only `title` is read.
See the [rule examples and configuration](../rules/react/exhaustive-deps.md).

## Design and boundaries

The parser represents shorthand with a prop name but no expression. The
existing callback walk checks those names on self-closing and paired elements,
including optional shorthand. It resolves each name in the element's scope and
checks that the same binding is visible at the hook. Callback-local shadows
and [stable values](stable-module-function-aliases.md) remain excluded.
The walk still visits explicit values, spreads and children normally.

For `React.useMemo0(render)`, the hook's scope identifies `render`. Each
resolved initializer then supplies its own lexical scope from the existing
expression map. The walk starts in the final callback's scope, so a later
binding cannot change what it reads. The hook's scope still determines whether
that same binding is visible and covered by the dependency list. A shadowed
capture is not reported under the name of an unrelated replacement binding.

## Direct hooks after unresolved opens

After an unresolved `open ReactNative`, `React.useMemo1(() => renderItem(), [])`
still reports `renderItem` when the parameter is declared after the open.
Supplying `[renderItem]` covers the dependency.

The semantic model retains previously visible modules separately from normal
lookup. Only `react/exhaustive-deps` consults that evidence, and only for
direct `React` members when normal resolution failed. It checks the original
module and member identities, including for stable setters, dispatchers and
refs. Known `React` replacements take precedence, even if they re-export
individual hooks. This assumes an unknown module does not introduce its own
`React`. The rule does not recover hidden values, aliases or unqualified
hooks, and an unknown `include` clears the evidence.

## Validation

On 2026-12-20, the #65 regression failed before the fix (expected one finding,
got zero). After the fix:

- `opam exec -- dune exec test/react_exhaustive_deps_test.exe` passed 45 cases,
  including nine JSX cases checking the diagnostic, range and exclusions.
- `_build/default/bin/main.exe --jsx-runtime react-dom --enable-rule react/exhaustive-deps Example.res`
  reported only `caption` at 7:26 for both versions of the issue example.
  Supplying `[caption]` to `useMemo1` or using a module-level constant was clean.
- `make build` and `make check` passed, including the CLI integration suite.
- `make coverage` passed with the repository's pinned Bisect already installed:
  95.00% for `react_exhaustive_deps.ml` and 96.61% overall.
- `node scripts/examples/audit-rule-examples.mjs _build/default/bin/main.exe "$FIXTURE_PROJECT"`
  compiled and checked all 262 examples with the [pinned fixture](../rules/README.md#compiler-audit).

### Named callback review (2026-12-20)

The shadowing regression failed on `d1098ed` (expected zero findings, got
one). After the scope correction:

- `opam exec -- dune exec test/react_exhaustive_deps_test.exe` passed 50 cases.
- `make build` passed. Repeating the CLI command above and checking
  `_build/default/bin/main.exe lsp --stdio --jsx-runtime react-dom --enable-rule react/exhaustive-deps`
  with `textDocument/didOpen` confirmed both JSX spellings: the module-level
  callback was clean, a callback capturing the component prop reported
  `caption`, and `[caption]` cleared it. The LSP also reported `caption`
  through an alias after the original callback name was rebound.
- `make check` and `make coverage` passed (95.00% for the rule and 96.61%
  overall). Repeating the compiler audit command above passed all 262 examples.

### Unresolved opens (#64; 2026-12-21)

On `9eb639a`, the original example exited 0 with `open ReactNative` or
`open Missing`, but reported `renderItem` without an open or after opening a
known empty module. The focused test reproduced the missing diagnostic.

- `make build`, `opam exec -- dune exec test/react_exhaustive_deps_test.exe`
  (68 cases) and `opam exec -- dune exec test/semantic_runtime_test.exe`
  (20 cases) passed.
- Repeating the CLI and LSP commands above with the #64 snippet reported only
  `renderItem` at 5:17 (LSP 4:16, zero-based). `[renderItem]` cleared the
  diagnostic. Both interfaces agreed for all 14 combinations of missing or
  supplied dependencies with the original open, another unknown module, no
  open, a known empty module, React shadows before and after the open, and
  an unknown include.
- `make check` passed, including OCaml lint (491 sources, no findings).
  `make coverage` passed with 96.32% for the rule, 93.74% for the semantic
  model and 96.62% overall. The compiler audit command above passed all
  262 examples with no skips.

## Historical planning record

The following is the original committed plan, preserved verbatim from
`3af3efc:docs/plans/react-exhaustive-deps-missed-captures.md`. It records
historical intent and validation instructions; current supported behavior and
integration validation status are described above.

````text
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
````

### Dated decisions and scope changes

- **2026-12-20 (#65):** JSX shorthand is a reference to its same-named binding.
  Collect it in the existing callback walk and apply the ordinary binding
  identity, visibility and stable-value checks. Keep explicit props and other
  JSX expressions on normal traversal.
- **2026-12-20 (PR #67 review):** Named callback aliases must be walked in
  their declaration scopes. A later same-named component parameter must not
  turn a module-level callback read into a reactive capture. Resolve aliases
  at their own initializer scopes while retaining hook-scope dependency and
  visibility checks.
- **2026-12-21 (#64):** Prefer a direct React hook diagnostic when the only
  uncertainty comes from an unresolved open, despite the possibility that the
  unknown module exports `React`. Require evidence of the built-in adapter
  before the open and absence of a visible replacement. Keep this evidence out
  of ordinary resolution. Do not recover bare calls, aliases or values hidden
  by the open, and do not treat unknown includes as opens. Apply the same
  recognition rule to stable setters and refs.
- **2026-12-21 (#64 review):** Checking only the member identity would
  recover a re-export from a known replacement module. Check the adapter's
  module origin as well and keep a regression for that case.

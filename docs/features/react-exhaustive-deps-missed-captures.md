# React hook dependency captures

Created: 2026-12-20
Last updated: 2026-12-20
Status: Partially implemented
Issue: [#65](https://github.com/jderochervlk/rescript-lint/issues/65)
Remaining work: [Unresolved opens (#64) and the original plan](../plans/react-exhaustive-deps-missed-captures.md)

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
This change does not alter hook recognition or module resolution.

For `React.useMemo0(render)`, the hook's scope identifies `render`. Each
resolved initializer then supplies its own lexical scope from the existing
expression map. The walk starts in the final callback's scope, so a later
binding cannot change what it reads. The hook's scope still determines whether
that same binding is visible and covered by the dependency list. A shadowed
capture is not reported under the name of an unrelated replacement binding.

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

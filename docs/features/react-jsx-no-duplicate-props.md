# Duplicate JSX props

Created: 2026-12-21
Last updated: 2026-12-21
Status: Implemented
Issue: [#68](https://github.com/jderochervlk/rescript-lint/issues/68)

## Purpose and usage

The opt-in [`react/jsx-no-duplicate-props`](../rules/react/jsx-no-duplicate-props.md)
rule reports every repeated name on a single opening tag. For example, in
`<li key="fixed" key />`, it highlights only the second `key`. ReScript
12.3.1 with JSX v4 compiles that example using the first key, even though
it rejects duplicates of ordinary props such as `disabled`.

```sh
rescript-lint --jsx-runtime react-dom --enable-rule react/jsx-no-duplicate-props Example.res
```

## Design and boundaries

The React DOM pass supplies each element to `React_jsx_no_duplicate_props`.
The rule scans `Jsx_model`'s named properties in source order with a fresh
set per element. An exact name match counts regardless of the prop's value,
shorthand or optional syntax. The parser's name range excludes the optional
`?` and value, so distinct occurrences stay separate when the pass removes
duplicate diagnostics. Spreads add no names and do not clear the set.

This rule does not infer a `children` prop from child content or change
hook dependency analysis. It offers no fix because the intended value is
unknown.

## Validation

Before implementation the issue example failed the parser-backed assertion
(one finding expected, none produced). The regression suite now covers
multiple ranges and messages, optional and shorthand syntax, spreads, nested
elements and absence of fixes.

On 2026-12-21 the following passed on Linux x64:

- `make build`, `opam exec -- dune exec test/react_jsx_no_duplicate_props_test.exe`
  (16 cases), `opam exec -- dune exec test/rule_catalog_test.exe` and
  `opam exec -- dune runtest test/integration --force`. The CLI fixture checks
  default silence, the adapter error and the second `key` at column 38.
- `make check` and `make coverage`: no OCaml lint findings across 493 sources,
  8/8 execution points in the rule, 93.90% for the DOM pass and 96.62% overall.
  The configuration test uses paths relative to `test/`; running its binary
  from the repository root failed two fixture lookups. It passed from `test/`
  and under Dune.
- `node scripts/examples/audit-rule-examples.mjs _build/default/bin/main.exe "$FIXTURE_PROJECT"`
  compiled and verified all 264 examples in the [pinned fixture](../rules/README.md#compiler-audit).
- `_build/default/bin/main.exe lsp --stdio --jsx-runtime react-dom --enable-rule react/jsx-no-duplicate-props`
  with `textDocument/didOpen` and the corresponding CLI `--format json`
  checks highlighted only the repeated names, including after an emoji.
  A per-file override enabled the diagnostic only for the selected file.
- `opam exec -- dune build --profile release @install`, `npm run prepare:licenses`,
  `npm test` (111 tests), `npm run test:rebuild`, `npm run pack:native` and
  `npm run test:package` passed. The generated schema and package inventory
  include all 125 rules, with 12 enabled by default.

## Historical planning record

Original plan from 2026-12-21, preserved as historical intent.

````markdown
# Report duplicate JSX props

Created: 2026-12-21
Last updated: 2026-12-21
Status: Planned
Issue: [#68](https://github.com/jderochervlk/rescript-lint/issues/68)
Feature documentation: pending

## Problem and intended outcome

ReScript 12.3.1 rejects many duplicate props but JSX v4 silently keeps only
the first `key`. Report each later occurrence at its name so users can decide
which value to keep, even before compilation.

## Scope and non-goals

Add `react/jsx-no-duplicate-props` as an opt-in correctness rule requiring
`react-dom`. Compare exact prop names on a single opening tag, including
optional and shorthand forms. Do not expand spreads, infer props from child
content, offer edits or change hook dependency analysis.

## Approach and decisions

Use the existing React DOM pass and the ordered `Jsx_model` properties.
Track seen names per element. Emit each duplicate at the property location,
not the element location, so diagnostics survive range-based deduplication.
Avoid a new traversal and keep the twelve default rules unchanged.

## Implementation steps

- [ ] Add parser-backed regressions for keys, mixed forms, multiple repeats,
  ranges, independent elements, spreads and clean inputs.
- [ ] Register and dispatch the rule; update catalog and packaging checks.
- [ ] Document compiler overlap, activation and limitations, using a repeated
  `key` in the compiler-checked example. Preserve this plan in the feature doc.

## Validation

Run `opam exec -- dune exec test/react_jsx_no_duplicate_props_test.exe`,
`make check`, `make coverage`, the compiler example audit and the npm
packaging gates in `CONTRIBUTING.md`. Check CLI activation, exact repeated
name ranges, adapter errors, no fixes and editor diagnostics. Record results
separately from these planned checks.

## Open questions and remaining work

None. A spread contributes no names but does not erase known names.
````

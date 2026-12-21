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

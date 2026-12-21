# Skip disabled duplicate-prop checks

Created: 2026-12-21
Last updated: 2026-12-21
Status: Planned
Issue: [#68](https://github.com/jderochervlk/rescript-lint/issues/68), [PR #71](https://github.com/jderochervlk/rescript-lint/pull/71)
Feature documentation: [Duplicate JSX props](../features/react-jsx-no-duplicate-props.md)

## Problem and intended outcome

Enabling another React DOM rule currently scans for duplicate props and
deduplicates findings that the linter later discards. When disabled for a
file, the rule should do neither.

## Scope and non-goals

Keep enabled findings, other rules and direct whole-pass callers unchanged.
Leave the general diagnostic deduplication algorithm for separate work.

## Approach and decisions

Pass the file's effective setting from `Rule_checks` to the DOM pass once.
Guard inspection itself rather than filtering after the scan.

## Implementation steps

- [ ] Test raw findings before the linter's final filter with another DOM rule on.
- [ ] Gate inspection, document the pass option and update the feature record.

## Validation

Run `opam exec -- dune exec test/react_jsx_no_duplicate_props_test.exe`,
`make check` and `make coverage`. Verify file overrides and compare CLI
timings against `715a1a4` on equal-size inputs with and without duplicates.

## Open questions and remaining work

None. Keep timing comparisons out of deterministic tests.

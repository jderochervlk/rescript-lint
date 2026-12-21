# `react/jsx-no-duplicate-props`

Report each repeated prop name on the same JSX element.

- Category: `correctness`
- Enabled by default: No
- Autofix: No

ReScript 12.3.1 rejects many duplicate props at compile time, but JSX v4
silently keeps only the first `key`. In the example below, every item gets
the key `"fixed"`, even though the shorthand looks like it supplies a unique key.

## Examples

### Incorrect

```rescript
let view = key => <li key="fixed" key title={key} />
```

### Correct

```rescript
let view = key => <li key title={key} />
```

## Configuration

```json
{"jsxRuntime":"react-dom","rules":{"react/jsx-no-duplicate-props":true}}
```

Run `rescript-lint --jsx-runtime react-dom --enable-rule react/jsx-no-duplicate-props Example.res`.
Set the rule to `false` to disable it. Enabling it without the React DOM
adapter produces an analysis error.

## Limitations

The rule compares exact names on DOM elements and components. Explicit,
shorthand and optional forms count alike. It reports the second and later
occurrences, not the first. It does not inspect spread contents, but
`<Card id {...props} id />` still repeats `id`. Nested elements are checked
separately. Child content does not count as an explicit `children` prop.
Choose which value to keep manually.

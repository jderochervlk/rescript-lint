# `react/exhaustive-deps`

Include captured reactive values in supported React hook dependency lists.

- Category: `correctness`
- Enabled by default: No
- Autofix: No

Effects and other supported hooks can observe stale values when a callback captures a changing value omitted from its dependencies. Checks cover recognized numbered ReScript bindings and dependency arrays/tuples. `false` disables the rule.

For a named callback, the rule resolves captured names where the callback was
defined. If `render` reads a module-level `caption`, calling `React.useMemo0(render)`
inside a component with a `caption` prop does not make that prop a dependency.

## Examples
### Incorrect
```rescript
@react.component
let make = (~userId, ~loadUser) => {
  React.useEffect1(() => {
    loadUser(userId)
    None
  }, [])
  React.null
}
```
### Correct
```rescript
@react.component
let make = (~userId, ~loadUser) => {
  React.useEffect2(() => {
    loadUser(userId)
    None
  }, (userId, loadUser))
  React.null
}
```

### Incorrect: JSX prop shorthand

`<Preview caption />` reads `caption` just like `<Preview caption={caption} />`.
Without a dependency, the memoized element keeps the initial caption.

```rescript
module Preview = {
  @react.component
  let make = (~caption) => React.string(caption)
}

@react.component
let make = (~caption) => React.useMemo0(() => <Preview caption />)
```

### Correct: JSX prop shorthand

```rescript
module Preview = {
  @react.component
  let make = (~caption) => React.string(caption)
}

@react.component
let make = (~caption) => React.useMemo1(() => <Preview caption />, [caption])
```

## Configuration
```json
{"jsxRuntime":"react-dom","rules":{"react/exhaustive-deps":true}}
```
Run with `npx rescript-lint --config rescript-lint.json src/Example.res`.

## Limitations
If the linter cannot resolve `open ReactNative`, it still checks direct calls
such as `React.useMemo1(() => renderItem(), [])` when the built-in React
binding was visible before the open. It reports `renderItem` if it is a
component parameter declared after the open. Supplying `[renderItem]` covers
the read.

This assumes the unknown module does not export its own `React`. A known
replacement takes precedence. The rule does not guess bare hooks, recover
lost aliases or restore values hidden by the open.

Tracks identity/field paths, aliases and shadowing; excludes module-level values and known stable setters/refs. Arbitrary custom-hook contracts and dynamic callback/dependency expressions can remain unknown. Findings are not rewritten. Missing adapter or required analysis information is an analysis error, distinct from a clean result.

# Proposal

## Why

DSL prop values currently reject any Elixir expression that is not a literal, `@ref`, loop/defui variable, or `compute/1` wrapper. This forces common cases like `selected: @plan == "starter"` to be rewritten as `selected: compute(fn assigns -> assigns[:plan] == "starter" end)`, which is noisy and obscures intent. The same limitation blocks other ref-bearing expressions (`!@flag`, `@count + 1`, `@name <> "!"`) in prop positions even though `if`/`unless` conditions already accept operator expressions over refs.

## What Changes

- Allow Elixir expressions that contain at least one `@ref`, in-scope loop variable, or `defui` argument to be used directly as component prop values. Expressions are compiled to render-time evaluation against current assigns/bindings (same resolution model as `compute/1`).
- Extend the same ref-expression support to `if`/`unless` conditions and `for` filter/id expressions so condition parsing is no longer limited to the fixed operator allowlist when refs are present (e.g. `@name <> ""`, `String.starts_with?(@name, "A")`).
- Keep the existing helpful compile error for unsupported expressions that contain no refs, preserving guidance toward `@ref` or `compute/1`.
- Preserve all existing behavior for literals, `@ref` paths, loop/defui refs, `compute/1`, condition operators, and legacy DSL syntax.

## Capabilities

### New Capabilities

- (none)

### Modified Capabilities

- `ui-screen-dsl`: prop values and conditions accept general ref-bearing Elixir expressions evaluated at render time; non-ref unsupported expressions still fail with actionable guidance.

## Impact

- Affected code: `lib/dala/spark/dsl.ex` (value/condition conversion), `lib/dala/spark/transformers/render/values.ex` and possibly `markers.ex` (render-time evaluation of expression IR), `lib/dala/spark/transformers/render.ex` (ref collection/warning walk for new IR shapes).
- Affected tests: `test/dala/spark/*` (new cases for prop expressions, conditions, loops/defui interaction, and error-path regression).
- Affected docs: `guides/spark_dsl.md`, `skill-generate-screen-dsl.md` (document ref-bearing expressions and the remaining `compute/1` use cases for ref-free/complex logic).
- No API break, no dependency change, no wire/protocol change.

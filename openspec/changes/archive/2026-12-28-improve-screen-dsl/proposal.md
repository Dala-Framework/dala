# Proposal

## Why

The Spark DSL is the primary declarative authoring surface for Dala screens, but it
currently has correctness defects and ergonomic gaps that make real screens harder to
write and trust than hand-written widget trees:

- References and loop variables break in common compositions: `@attr` inside a `for`
  loop is baked at compile time (rendering empty/static values), dotted references
  like `@user.name` embed raw AST or crash string interpolation, nested loop variables
  are rejected, and `if item.done` crashes the compiler formatter.
- Controls silently do the wrong thing: `for` filters/clauses are ignored without
  error, multiple `screen` blocks overwrite each other, `compute(&fun/1)` leaks AST
  into props, and `native_view MyApp.Chart` embeds an alias AST instead of a module.
- The DSL and `Dala.Ui.Widgets` produce different nodes for equivalent components
  (variant defaults, `list` `data`→`items` transform, alignment normalization), and
  registry metadata disagrees with widget constructors (e.g. `list_item` has no
  widget constructor and is categorized as a leaf despite being a container).
- Basic authoring conveniences are missing: boolean/comparison conditions beyond bare
  refs, derived/computed state, filtered/keyed loops, forward-declared or shared
  reusable components, concise attribute declarations, and actionable diagnostics
  (compiles also emit a spurious `@_spark_dsl_opts` warning).

Every screen author pays these costs, and the gaps push teams back to manual
`render/1` trees, so the DSL should be hardened and made more expressive before more
screens and examples depend on it.

## What Changes

- Fix reference and expression compilation:
  - Support dotted paths in bare refs, string interpolation, loop items, and `defui`
    parameters (`@user.name`, `"Hello @user.name"`, `item.user.name`) with nil-safe
    resolution and compile-time root-ref validation.
  - Compile conditions and loop bodies at render time in lexical scope so `@ref`s,
    loop variables, nested loops, and conditionals inside loops work and update when
    assigns change.
  - Support common condition operators (`and`/`or`/`not`, `&&`/`||`/`!`, comparisons,
    `in`) over refs, loop vars, and literals; keep `compute/1` as the escape hatch and
    reject unsupported expressions with a clear compile error.
- Fix and expand `for` loops:
  - Support Elixir-style filters (`for item <- @items, item.done do ... end`),
    keyed ids from dotted paths/refs/computed expressions, nested loops with outer
    bindings, and unique stable child ids.
  - Reject unsupported clauses (multiple generators in one `for`, `into:`, `uniq:`,
    `reduce:`, unknown options) at compile time instead of silently ignoring them.
- Add authoring conveniences:
  - `computed :name, fn assigns -> ... end` derived attributes resolved at render time
    and usable via `@name`.
  - Optional attribute type inference from literal defaults plus compile-time checks
    for invalid types, default/type mismatches, duplicate attributes, and duplicate
    `screen` sections.
  - Reusable `defui` components may be defined below their call site, accept arguments
    inside loops/conditionals, and can be shared across screens from component modules
    via `use Dala.Spark.Components` + `use Dala.Spark.Dsl, components: [...]`; handler
    verification includes handlers referenced in `defui` bodies.
- Unify component handling through the registry:
  - Add registry metadata for positional content and canonical props; make `list_item`
    a container with a widget constructor; reconcile widget filter sets with the
    component registry so every registered prop is accepted.
  - Share normalization (prop filtering, variant defaults, aliases/alignment,
    transforms, defaults) between DSL and `Dala.Ui.Widgets` so equivalent screens
    produce identical node maps; fix `list`, `native_view`, and module-alias positional
    arguments.
- Improve diagnostics and documentation:
  - All DSL failures raise `CompileError` with real file/line, offending input, and
    suggestions (unknown component/prop, invalid condition, unsupported loop clause,
    wrong `defui` arity, duplicate screen/attribute); remove internal parser crashes
    and the `@_spark_dsl_opts` warning.
  - Update `guides/spark_dsl.md` and `skill-generate-screen-dsl.md` (and generated
    component reference) to document actual behavior and new syntax.
- Preserve backward compatibility: existing `screen name:`, `attributes`,
  `dala do ... end` (still deprecated), `@ref`, `compute/1`, keyed `for`, and event
  handler shapes continue to compile and render.

## Capabilities

### New Capabilities
- `ui-screen-dsl`: declarative screen authoring semantics — reference paths and
  render-time expression evaluation, loop/conditional scoping and filters, computed
  attributes, validated concise attributes and single-screen sections, local/shared
  `defui` components, diagnostics, and DSL documentation.

### Modified Capabilities
- `ui-component-catalog`: require complete registry metadata and parity across
  registry metadata, widget constructors, and DSL rendering for every registered
  component (categories, canonical props, positional content, defaults/transforms).

## Impact

- Affected runtime code: `lib/dala/spark/dsl.ex`,
  `lib/dala/spark/transformers/render/{builder,values,markers}.ex`,
  `lib/dala/spark/dsl/entities.ex`, `lib/dala/spark/dsl_verifier.ex`,
  `lib/dala/spark/dsl_compile_hook.ex`, `lib/dala/ui/component.ex`,
  `lib/dala/ui/widgets/**`, and related render/list expansion helpers.
- New public surface: `Dala.Spark.Components` (shared `defui` modules), `computed`
  attribute declarations, DSL options for `use Dala.Spark.Dsl` (`components:`), richer
  `for` filters and condition expressions. Existing syntax remains supported.
- Tests and docs: expand `test/dala/spark/**` and `test/dala/ui/**` regression/parity
  coverage; update `guides/spark_dsl.md`, `skill-generate-screen-dsl.md`, and
  component metadata docs.
- No native protocol or binary wire format changes; generated node maps remain the
  same shape consumed by `Dala.Renderer`.

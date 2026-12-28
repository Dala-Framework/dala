# Design

## Context

See `proposal.md` for motivation and `specs/ui-screen-dsl/spec.md` +
`specs/ui-component-catalog/spec.md` for the observable contracts.

Current architecture that this design must work with:

- `Dala.Spark.Dsl` (`lib/dala/spark/dsl.ex`) is a **custom AST parser** layered on
  Spark: `screen/2`, `attributes/1`, `defui/2`, and `dala/1` macros parse block AST
  into entity structs and store them through Spark section state / persistence, then
  Spark transformers (`GenerateMount`, `Render`, `Pubsub`) emit `mount/3`,
  `render/1`, and PubSub routing. Spark's own entity-macro code generation is
  already bypassed for these sections.
- `Dala.Spark.Transformers.Render.Builder` turns entities into quoted AST for
  `render/1`. For `for` entities it currently **evaluates child AST at compile time**
  via `Code.eval_quoted(assigns: [])` and relies on marker substitution at runtime;
  this is the root cause of assign refs being baked inside loops and loop
  conditionals disappearing.
- References/values are represented as markers (`{:dala_ref, name}`,
  `{:loop_ref, var, field}`, `{:defui_arg, var}`), and `Values.build_value_ast/2`
  emits syntax that reads a hygienic `assigns` variable.
- Component metadata lives in `Dala.Ui.Component` (names, categories, props,
  defaults, transform, docs); `Dala.Ui.Widgets` constructors maintain their own
  allowed-prop lists, variant defaults, alignment normalization, and transforms
  separately from the DSL. `Dala.Spark.Dsl.Entities` derives structs/entities from
  the registry but hardcodes positional-arg rules and singleton lists.
- Compile-time checks are split between parse-time errors in `dsl.ex` and
  `Dala.Spark.DslVerifier` + `Dala.Spark.DslCompileHook` (`@before_compile`) and
  `@after_verify` handler warnings.

Constraints:

- Keep the generated node map shape (`%{type:, props:, children:}` plus
  `:conditional`/`:for` internal nodes) and `Dala.Ui.List.expand/4` contract; no
  native protocol/wire changes.
- Existing test suites (`test/dala/spark/**`, `test/dala/ui/**`), examples, and
  guides rely on existing syntax and selected generated ids (`for:item-1`).
- OTP 28: regex literals with `~r//` are unsafe; continue compiling regexes at
  runtime (AGENTS.md rule #9).

## Goals / Non-Goals

**Goals:**

- Compile DSL content into render-time code with lexical scope so refs, loop
  variables, nested loops, conditionals, and `defui` arguments compose correctly.
- Add expressive, predictable authoring features (dotted references, condition
  operators, loop filters, computed attributes, concise attributes, forward/shared
  `defui`) without breaking existing screens.
- Make the component registry the single source of truth for values, props,
  category, positional arguments, and normalization shared by Widgets and DSL.
- Produce actionable `CompileError`s with line numbers/suggestions and clean
  compilation (no internal parser errors or `@_spark_dsl_opts` warnings).

**Non-Goals:**

- Rewriting the DSL as pure Spark entities/macros. Spark entities cannot express
  arbitrary `if`/`for`/`defui` blocks cleanly, and the custom parser is the basis
  for backward compatibility.
- Adding new UI components beyond metadata/constructor correctness (notably making
  `list_item` a proper container with a widget constructor).
- Changing event payload shapes, navigation APIs, PubSub semantics, binary protocol,
  or native renderer behavior.
- Allowing arbitrary Elixir expressions in conditions/loop sources beyond the
  documented operator subset + `compute/1` escape hatch.
- Changing `Dala.Screen` lifecycle or `mount/3` order beyond render-time derived
  values.

## Decisions

### 1. Keep the custom AST parser, formalize it as a small compiler with IR

Introduce an explicit internal value/condition IR instead of passing raw AST or
ad-hoc markers around. Example IR forms (names illustrative; keep existing marker
shapes readable by the builder for compatibility):

- `{:ref, path}` — attribute/computed/framework path (`[:user, :name]`);
  single-segment `{:dala_ref, :name}` continues to be accepted/produced where
  existing tests expect it (extend to `{:dala_ref, [root | rest]}` for dotted paths).
- `{:loop_ref, var, [fields...]}` / existing `{:loop_ref, var, field}` / `{:loop_ref, var}`.
- `{:defui_arg, var}` / `{:defui_arg, var, [fields...]}`.
- `{:compute, fn_ast}` for `compute(fn ... end)` **and** `compute(&Mod.fun/arity)`
  (normalize captures into a callable before AST generation).
- `{:op, op, [args...]}` for supported condition operators.
- Literal tuples/lists/maps with IR converted recursively.

Parse-time validation rejects malformed values with `CompileError`, and the Builder
turns IR into quoted AST. This keeps parse-time data serializable for
`__spark_dsl__`, verifier diagnostics, and `defui` AST generation, while fixing the
confusion between parse-time data and runtime AST.

### 2. Compile loops and conditions as closures, never `Code.eval_quoted`

`Render.Builder` generates row bodies inside the `items_fn` closure where the loop
variable and `assigns` are bound parameters:

- `for` node props: `enum` (render-time expression/ref/list), optional `filter_fn`
  (takes `(item, assigns)` and captures outer loop bindings when nested), and
  `items_fn` (existing arity 3 `(parent_id, item, assigns)` contract; keep arities
  2/1 fallbacks). Nested loops generate inner `items_fn`/`filter_fn` closures inside
  the outer row body, so outer loop variables are captured lexically instead of
  rejected.
- Child entities inside a loop are emitted as runtime expressions in that closure,
  not evaluated at transform time. This fixes `@attr` inside loops, per-row
  conditionals, nested paths, defui args, and nested loops in one change.
- Conditionals compile to `%{type: :conditional, props: %{condition: expr}, ...}`
  plus branch node lists; because the whole tree is generated as render-time code,
  branch content also evaluates against current item/assigns. `Dala.Ui.List.expand/4`
  keeps supporting both literal conditions and 1-arity functions, and its `:for`
  clause applies `filter_fn` before invoking `items_fn`.
- Loop keys compile to a value expression evaluated per item (`item.meta.id`,
  `@selected`, compute, etc.); keep `to_string`-style keys and existing
  `for:item-1` output for a direct loop field to preserve tests/diff behavior.
  Descendant ids use an indexed path (`row_id:c0`, `row_id:c0:c1`, …) so multiple
  children get unique stable ids instead of the current duplicate `:c` id.
- Nil-safe path access goes through a runtime helper (e.g.
  `Dala.Renderer.fetch_path(term, path)`) supporting maps/structs and returning `nil`
  on missing intermediate values; string interpolation regex is extended to dotted
  paths at runtime and uses the same helper with `to_string`.

Alternative considered: patching the existing `Code.eval_quoted` path to inject
`assigns` at runtime. Rejected because it still bakes structure/ids at compile time
and cannot support nested loops/defui scopes or filter functions cleanly.

### 3. Condition/expression operator subset compiled recursively

Conditions support literals, refs/loop vars/defui params, `compute/1` (fn or
capture), boolean operators (`and`, `or`, `not`, `&&`, `||`, `!`), comparisons
(`==`, `!=`, `===`, `!==`, `<`, `<=`, `>`, `>=`), and `in`. The expression compiler
recursively validates/transforms AST; unsupported calls or constructs raise
`CompileError` at the condition line with the `compute(fn assigns -> ... end)`
suggestion. Avoid calling `Macro.to_string/1` on non-AST marker tuples (the current
`if item.done` crash) — format from the original captured AST instead.

### 4. Deferred compile-time validation for forward and shared `defui`

- Local `defui` calls that do not match a registry component or already-registered
  `defui` become deferred `:component` markers carrying name/args/line; the
  `defui` macro registers `{name, arity, handler_refs, file, line}` metadata. The
  compile hook (`@before_compile`) resolves all deferred calls against local registries,
  validating arity and raising "Unknown component … Did you mean …" when no
  definition exists. This allows `screen`/`defui` bodies to call components defined
  later in the module.
- Add `Dala.Spark.Components` as a small module macro: it imports the same `defui`
  parsing/emission, emits public component functions `(assigns, args...)` and
  `__dala_defui__/0` metadata (name, arity, handler references with lines, source
  file). `use Dala.Spark.Dsl, components: [Mod]` stores imported modules in module
  attributes, ensures they are compiled, and lets the parser/codegen resolve calls
  to the component module (calls emit `Mod.name(assigns, args...)` inside row/render
  closures). Arity validation happens at compile time from exported metadata.
- Handler verification collects event atoms from entity trees **and** local/shared
  `defui` metadata (including line/file info) so missing/unused handler diagnostics
  cover component bodies. `__spark_dsl__` persists the metadata needed by
  `mix dala.verify --dsl`.
- `defui` arg markers compile to bound function parameter variables in `defui`
  bodies; loop closures capture them lexically, removing the current "defui params
  cannot cross into for" restriction.

### 5. Computed attributes as render-time derived assigns

Add a `computed` entity in the `attributes` section:
`computed :name, fn assigns -> ... end` (also normalize `&fun/1` captures).
Parse-time checks reject duplicate names across attributes and computed entries,
and the `@ref` verifier treats computed names as declared. The Render transformer
prefixes generated `render/1` with sequential evaluation in declaration order:

```elixir
assigns = Map.put(assigns, :subtotal, fun1.(assigns))
assigns = Map.put(assigns, :total, fun2.(assigns))
```

so later computed bodies receive earlier computed values, and all existing value
compilation (`assigns[:name]`) resolves them naturally. Computed values are
render-only derived view state; they are not added to `socket.assigns` and are
documented as such. Alternative considered: recomputing inside `Dala.Socket.assign/3`.
Rejected because it changes runtime state semantics and handler visibility; derived
view values belong to the render function.

### 6. Attribute declarations: inference and validation

Parse `attribute` arguments as `(name, type?, opts)` where opts may be
`default: value` (keyword) or a bare positional default (existing accepted form).
When type is omitted and a literal default exists, infer the type from the literal
(`integer`, `float`, `string`, `boolean`, `atom`, `list`, `map`); `nil` or expression
defaults require an explicit type. Validate explicit type against the shared
`valid_attribute_types` list, literal defaults against the type, and duplicate
attribute names at parse time via `CompileError`. Non-literal default expressions
remain supported and are emitted into generated `mount/3` exactly as today.
Duplicate `screen` blocks are detected via a module attribute/Process marker and
raise a `CompileError` naming both lines instead of overwriting.

### 7. Registry metadata and shared component normalization

- Extend `Dala.Ui.Component` struct metadata with an explicit positional mapping
  (e.g. `positional: [:text]` / `positional: [:module]` / `[]`) and rely on
  `children_key` for containers. Update entries so `Dala.Spark.Dsl.Entities`,
  docs/verifier output, and the parser derive positional args from metadata rather
  than hardcoded lists/first-prop guesses. Fix `list_item` to `category: :container`,
  `children_key: :children`, and add its missing `Dala.Ui.Widgets.list_item/2`
  constructor.
- Centralize normalization in the component layer (e.g. a canonical
  `Dala.Ui.Component.normalize_props/2` or shared builder used by both
  `Dala.Ui.Widgets` and the DSL builder): drop unknown props, normalize aliases
  (alignment/cross-alignment, scroll direction/indicator names), apply variant
  presets for text, apply `component.transform` (`list` `data`→`items`), and apply
  defaults consistently. `list_item` and all registry components go through it.
  Widget public arities (`native_view(module, props)`, `safe_area` special forms,
  etc.) remain but delegate to the shared normalization.
- Reconcile registry prop lists with widget accepted props and the renderer
  protocol names (accessibility props applied systematically; layout border/justify
  props; scroll canonical props). Add characterization/drift tests first:
  every registered component has a widget constructor, all registry props survive
  construction, and equivalent DSL/Widgets declarations produce equal node maps.
- Positional values in the DSL: module aliases are resolved to module atoms before
  IR/value generation (fixes `native_view MyApp.Chart`); containers accept an empty
  body or no `do` block as an empty-children container; leaf children errors remain.

### 8. Diagnostics and Spark integration cleanup

- Centralize parse/validation errors in a helper that raises `CompileError` with
  `file`/`line` from AST metadata and descriptions that include the offending
  snippet and `DslVerifier.closest_match/2` suggestions. Never let formatter or
  marker internals leak as runtime exceptions.
- Clean up Spark integration so `use Dala.Spark.Dsl` compiles without the
  `@_spark_dsl_opts` warning (register/initialize the attribute Spark expects or
  align with its `@before_compile` expectations), while keeping `ensure_extensions`,
  `__spark_dsl__`, and `__dala_after_verify__` behavior intact.
- Update guides and the screen-generation skill in the same change; add
  doc-snippet/example compile coverage where practical so documented syntax stays
  honest.

## Risks / Trade-offs

- **Hygiene and scoping bugs in generated closures** (assigns/loop var shadowing,
  nested loops, defui params) → Mitigate with focused compile-and-render tests for
  each composition (refs in loops, conditionals in loops, nested loops, defui in
  loops, shared components), plus keep `Render.build_nodes_ast/1` unit tests.
- **Shared normalization changes existing Widget node outputs** (native expects
  specific prop names/shapes) → Mitigate by capturing characterization tests of
  current widget outputs first, aligning canonical names with renderer protocol
  tags, and running the full Elixir suite + example compiles. Only change prop
  behavior where registry/widgets disagree and document canonical names.
- **Loop id changes may affect diff/patch expectations** → Keep the existing id
  scheme (`for:item-<key>`, `:erlang.phash2` fallback) for row roots and only make
  descendant ids unique with indexed suffixes; update/add tests for stable diffing.
- **Forward `defui`/shared component validation happens later (before_compile)** →
  Validate unresolved component markers explicitly in the compile hook, with line
  numbers captured at the call site; add tests for forward calls, unknown names,
  wrong arity, and imported component failures.
- **Computed attributes are not in `socket.assigns`** → Document clearly in
  guides/skill and test that handlers/tests read base assigns while render uses
  computed values; avoid exposing confusing partial state.
- **`compute/1` capture normalization** (`&Mod.fun/1`) could alter AST/hygiene →
  Normalize captures into anonymous fns or pass `&Mod.fun/1` through
  `Dala.Renderer.resolve_prop/2` (which already accepts 1-arity functions); test
  local captures and remote function captures.
- **Circular shared component imports** → Detect cycles during module compile /
  component metadata resolution and raise a clear `CompileError`; document that
  components should form a DAG.

## Migration Plan

Land in isolated stages, each with tests green before the next:

1. **Parser/IR correctness**: expression IR, dotted refs/interpolation, loop and
   condition closure codegen, loop filters/validation, condition operators, nested
   loops, unique ids, actionable parse errors, Spark warning cleanup. No new
   syntax required for existing modules.
2. **Authoring features**: computed attributes, attribute inference/validation,
   duplicate screen/attribute errors, `defui` forward references and shared
   `Dala.Spark.Components` with handler verification.
3. **Catalog/Widgets parity**: registry metadata (`positional`, category fixes,
   `list_item` constructor), shared normalization, widget/DSL parity and drift
   tests.
4. **Docs/examples**: update `guides/spark_dsl.md`,
   `skill-generate-screen-dsl.md`, generated component reference, and validate
   example apps compile.

No data or protocol migration is needed; existing screens remain source-compatible.
Each stage is independently revertible (the main observable additions are optional
new syntax and bug fixes). Roll back by reverting the stage's commits; no persisted
state depends on new node keys except internal `:for` props consumed at expansion.

## Open Questions

None blocking. Component-by-component canonical alias choices (e.g. scroll
direction/indicator naming) will be finalized during the catalog sweep against the
renderer protocol names while preserving existing runtime-accepted aliases.

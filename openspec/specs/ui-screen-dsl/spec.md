# Screen DSL Specification

## Purpose

Defines how authors declaratively build Dala screens: state attributes, derived values, references, control flow, reusable components, diagnostics, and authoring documentation.

## Requirements

### Requirement: Reference paths resolve at render time
The DSL SHALL resolve attribute references with dot-separated paths (`@user.name`, `@a.b.c`), including inside strings, loop items, and `defui` parameters, using nil-safe traversal so missing intermediate values render empty rather than crash.

#### Scenario: Dotted reference in a prop resolves
- **WHEN** a screen with `attribute :user, :map, default: %{name: "Ann"}` renders `text "Hi", text: @user.name`
- **THEN** the rendered text prop is `"Ann"`

#### Scenario: Dotted reference interpolates in a string
- **WHEN** a screen renders `text "Hello @user.name"` and the `user` assign changes to `%{name: "Bob"}`
- **THEN** the rendered text changes to `"Hello Bob"`

#### Scenario: Missing path segment renders empty without crashing
- **WHEN** a screen renders `text "Hello @user.name"` while `user` is `nil`
- **THEN** rendering succeeds and the text becomes `"Hello "`

#### Scenario: Loop item and defui parameter paths resolve
- **WHEN** a `for item <- @items` renders `text item.user.name` or passes `item.user` to a `defui` that renders `user.name`
- **THEN** each row renders the nested field value

#### Scenario: Undeclared reference root warns
- **WHEN** a screen uses `@missing.field` without declaring `:missing`
- **THEN** compilation warns that `@missing` is not a declared attribute

### Requirement: Attribute references inside loops are render-time values
Attribute references inside `for` blocks SHALL be evaluated against current assigns at render time rather than baked during compilation, and conditionals inside loops SHALL evaluate per row.

#### Scenario: Assign referenced inside loop updates on re-render
- **WHEN** a `for` body renders `text "hi @name"` and the `name` assign changes between renders
- **THEN** every row's text reflects the current `name` value

#### Scenario: Conditional inside loop uses loop variable
- **WHEN** a `for item <- @items` contains `if item.done do text "done" end`
- **THEN** compilation succeeds and only rows with `done: true` render the text

#### Scenario: Conditional inside loop uses screen reference
- **WHEN** a `for` body contains `if @flag do text "flagged" end` and `flag` changes between renders
- **THEN** the presence of the flagged node follows the current `flag` value in every row

### Requirement: Nested loops share outer bindings
Nested `for` blocks SHALL allow inner sources, filters, conditions, and props to reference outer loop variables.

#### Scenario: Nested loop iterates an outer item field
- **WHEN** a screen renders `for group <- @groups do for item <- group.items do text item.n end end`
- **THEN** compilation succeeds and the rendered output contains every inner item

#### Scenario: Inner prop references outer loop variable
- **WHEN** an inner loop body renders `text group.name` while iterating `group`
- **THEN** each inner row renders the current outer group name

### Requirement: Loop row identities are stable and unique
`for` blocks SHALL support key expressions using loop paths, attribute refs, or `compute/1`, and SHALL assign unique stable ids to each row and its descendant nodes.

#### Scenario: Keyed loop supports nested key path
- **WHEN** a screen renders `for item <- @items, id: item.meta.id do ... end`
- **THEN** each row id includes the value of `item.meta.id`

#### Scenario: Keyed loop supports attribute reference
- **WHEN** a screen renders `for item <- @items, id: @selected do ... end`
- **THEN** the row prefix uses the current `selected` value instead of falling back to a hash

#### Scenario: Multiple children per row get unique ids
- **WHEN** a keyed `for` row renders a container with two child components
- **THEN** the row and each descendant node receive distinct ids derived from the row key

### Requirement: Loop filters omit non-matching rows
A `for` block SHALL accept Elixir-style filter expressions after the generator and evaluate them per item against the item, outer loop bindings, and assigns.

#### Scenario: Filter expression selects rows
- **WHEN** a screen renders `for item <- @items, item.done do text item.label end`
- **THEN** only items with `done` truthy are expanded

#### Scenario: Filter reacts to assign changes
- **WHEN** a filter references `@min_score` and `min_score` changes between renders
- **THEN** the expanded rows reflect the new threshold

### Requirement: Unsupported loop clauses fail compilation
A `for` block SHALL reject unsupported constructs at compile time with an actionable error instead of silently ignoring them, including multiple generators in one `for`, `into:`, `uniq:`, `reduce:`, and unknown options.

#### Scenario: Multiple generators are rejected
- **WHEN** a screen writes `for a <- @a, b <- @b do ... end`
- **THEN** compilation fails with an error explaining to use nested `for` blocks

#### Scenario: Unsupported keyword option is rejected
- **WHEN** a screen writes `for item <- @items, into: %{} do ... end`
- **THEN** compilation fails and lists the supported loop options

### Requirement: Conditions support expression operators
`if`/`unless` conditions SHALL accept any Elixir expression that contains at least one attribute reference, in-scope loop variable, or `defui` argument, evaluating it at render time against current assigns/bindings. This includes boolean/comparison operators (`and`, `or`, `not`, `&&`, `||`, `!`, `==`, `!=`, `<`, `<=`, `>`, `>=`, `in`), other Elixir operators (such as `<>`, `+`), and function calls whose arguments contain such refs. Unsupported expressions that contain no attribute ref, loop variable, or `defui` argument SHALL fail compilation with guidance to use `compute/1` or an attribute reference.

#### Scenario: Comparison condition compiles and renders
- **WHEN** a screen writes `if @count > 0 do text "positive" end`
- **THEN** compilation succeeds and the branch renders only when `count` is greater than zero

#### Scenario: Boolean combination of refs works
- **WHEN** a screen writes `unless @loading or @error do button "Reload", on_tap: :reload end`
- **THEN** the button renders only when both `loading` and `error` are falsy

#### Scenario: Loop variable comparison works
- **WHEN** a `for` body writes `if item.score >= @threshold do ... end`
- **THEN** the condition evaluates per item against both the item and current assigns

#### Scenario: Ref-bearing function call in condition works
- **WHEN** a screen writes `if String.starts_with?(@name, "A") do text "A-name" end`
- **THEN** compilation succeeds and the branch renders based on the current `name` value at render time

#### Scenario: Unsupported ref-free condition expression fails cleanly
- **WHEN** a condition uses an expression with no attribute ref or loop variable such as `String.upcase("x") == "Y"`
- **THEN** compilation raises a `CompileError` with a line number and suggests `compute(fn assigns -> ... end)` or an attribute reference

### Requirement: Computed attributes derive render-time values
The DSL SHALL support `computed :name, fn assigns -> ... end` declarations evaluated in declaration order during render, accessible via `@name` in props, strings, conditions, and loops, and refreshed whenever underlying assigns change.

#### Scenario: Computed attribute is usable via reference
- **WHEN** a screen declares `computed :total, fn assigns -> assigns[:price] * assigns[:qty] end` and renders `text "Total: @total"`
- **THEN** the text renders the computed total at render time

#### Scenario: Later computed value sees earlier computed value
- **WHEN** a second `computed` body reads a value produced by an earlier `computed` declaration
- **THEN** the later body receives the earlier computed value in its assigns argument

#### Scenario: Computed attribute updates after assign change
- **WHEN** a handler changes an underlying assign and the screen re-renders
- **THEN** references to the computed attribute render the new derived value

#### Scenario: Computed name collision fails compilation
- **WHEN** a `computed` declaration uses the same name as an existing attribute or computed declaration
- **THEN** compilation fails with an error naming the duplicate

### Requirement: Attribute declarations infer types and validate defaults
`attribute` SHALL allow omitting the type when a literal default makes it inferable (`:integer`, `:string`, `:boolean`, `:float`, `:atom`, `:list`, `:map`), and MUST validate explicit types, literal default/type compatibility, and duplicate names at compile time.

#### Scenario: Type is inferred from literal default
- **WHEN** a screen declares `attribute :count, default: 0`
- **THEN** the attribute is treated as `:integer` and initializes to `0`

#### Scenario: Literal default mismatch fails compilation
- **WHEN** a screen declares `attribute :count, :integer, default: "many"`
- **THEN** compilation fails explaining that the default does not match `:integer`

#### Scenario: Invalid explicit type fails compilation
- **WHEN** a screen declares `attribute :count, :decimal`
- **THEN** compilation fails listing the valid attribute types

#### Scenario: Duplicate attribute fails compilation
- **WHEN** a screen declares the same attribute name twice
- **THEN** compilation fails identifying the duplicate declaration

### Requirement: Each module defines at most one screen
Each screen module SHALL define at most one `screen` block; a second block MUST fail compilation with an error identifying the conflict instead of silently replacing the first.

#### Scenario: Duplicate screen block fails compilation
- **WHEN** a module contains two `screen do ... end` blocks
- **THEN** compilation fails with an error naming the duplicate screen definition

#### Scenario: Inferred screen name still works
- **WHEN** a module `MyApp.CounterScreen` defines a single `screen do ... end` without `name:`
- **THEN** the screen name is inferred as `:counter`

### Requirement: Local reusable components support forward references
`defui` components SHALL be callable before their textual definition in the same module, accept arguments inside loops and conditionals and inside their own bodies, and fail compilation on wrong arity or unknown component names with suggestions.

#### Scenario: defui is called before it is defined
- **WHEN** a `screen` block calls `task_row(item)` and `defui task_row(item)` appears below the screen block
- **THEN** compilation succeeds and renders the component at each call site

#### Scenario: defui parameter is used inside a loop in its body
- **WHEN** a `defui` body contains `for item <- heading.items do text item end` using its `heading` parameter
- **THEN** the loop expands using the passed parameter value

#### Scenario: Wrong defui arity fails compilation
- **WHEN** a screen calls a one-argument `defui` with zero arguments
- **THEN** compilation fails with an error stating the expected arity

#### Scenario: Unknown component suggests a close match
- **WHEN** a screen calls `colum do ... end`
- **THEN** compilation fails and suggests `column`

### Requirement: Reusable components can be shared across screens
Component modules using `Dala.Spark.Components` SHALL define reusable `defui` components that screens import via `use Dala.Spark.Dsl, components: [...]`; calls MUST validate arity and event handlers referenced in component bodies MUST participate in missing/unused handler diagnostics.

#### Scenario: Shared component renders in multiple screens
- **WHEN** two screens import the same component module and call a shared `defui` component
- **THEN** both screens render the component's nodes with their own assigns

#### Scenario: Missing handler referenced by shared component warns
- **WHEN** a shared component uses `on_tap: :save` and an importing screen has no `handle_event(:save, _, _)` clause
- **THEN** compilation warns that `:save` is missing in that screen

#### Scenario: Shared component wrong arity fails compilation
- **WHEN** a screen calls an imported component with the wrong number of arguments
- **THEN** compilation fails stating the expected arity

### Requirement: DSL component nodes match Widgets nodes
A component declared in the DSL SHALL render the same node type, props, and children as the equivalent `Dala.Ui.Widgets` construction after shared normalization (prop validation, variant defaults, aliases, alignment, transforms), including `list` `data`→`items` conversion and module-alias positional arguments.

#### Scenario: Variant defaults match Widgets
- **WHEN** a screen renders `text "Title", variant: :heading` through the DSL
- **THEN** its props match `Dala.Ui.Widgets.text(text: "Title", variant: :heading)` including variant-derived text size and weight

#### Scenario: List transform applies in DSL
- **WHEN** a screen renders `list :history, data: @items`
- **THEN** the rendered list node has an `items` prop and no `data` prop

#### Scenario: Module alias positional argument renders module atom
- **WHEN** a screen renders `native_view MyApp.Chart, id: :revenue`
- **THEN** the rendered `module` prop is the module atom `MyApp.Chart`, not an alias AST

### Requirement: DSL errors are actionable compile errors
DSL authoring errors SHALL raise `CompileError` with source file and line, the offending construct, and a suggestion when a close component or prop exists; internal parser/formatter crashes and spurious `@_spark_dsl_opts` warnings MUST NOT occur. Build-time verification diagnostics (compile hook and `mix dala.verify --dsl`) SHALL report the same issues with consistent severity, identify the affected module/screen and source location when known, include a component path/breadcrumb for nested component issues, and state a concrete fix hint when one can be determined.

#### Scenario: Unknown prop error includes suggestion
- **WHEN** a screen passes `weight: "bold"` to `text`
- **THEN** compilation fails at that line and suggests `:font_weight`

#### Scenario: Clean DSL screen compiles without internal warnings
- **WHEN** a valid screen module using `use Dala.Spark.Dsl` compiles
- **THEN** compilation emits no warning about `@_spark_dsl_opts`

#### Scenario: Invalid condition reports source line
- **WHEN** a screen contains an unsupported condition expression
- **THEN** the compile error points at the condition's source line rather than raising an internal formatter error

#### Scenario: Nested component error includes a component path
- **WHEN** a nested component inside a screen fails DSL verification (for example an unknown prop on a `text` inside `column > row`)
- **THEN** the diagnostic identifies the screen/module and includes a component path breadcrumb that locates the failing component

#### Scenario: Compile hook reports severity consistently
- **WHEN** compile-time DSL verification finds an error-level issue
- **THEN** the compiler output labels it as an error (not a warning) and the build still fails with a compile error for that issue

#### Scenario: Missing handler diagnostic is actionable
- **WHEN** a screen references an event handler that has no matching `handle_event` clause
- **THEN** the diagnostic names the handler, identifies where it was referenced, and tells the developer what handler clause is missing

#### Scenario: mix dala.verify reports actionable locations
- **WHEN** a developer runs `mix dala.verify --dsl` on a project with DSL issues
- **THEN** each reported issue includes module/screen context, file and line when available, and the same fix hint shown by build-time diagnostics

### Requirement: Legacy DSL syntax remains compatible
Existing DSL syntax—flat `attributes`/`screen` sections, deprecated `dala do ... end`, `@ref` interpolation, `compute/1`, keyed `for`, `screen name:`, and event tuple handlers—SHALL continue to compile and render without source changes.

#### Scenario: Existing screen with dala wrapper still renders
- **WHEN** a module uses `dala do attribute ...; screen name: :legacy do ... end end` with `@ref`, `compute/1`, and keyed `for`
- **THEN** the module compiles and renders equivalent output to the pre-change DSL

#### Scenario: Event tuple handler still resolves
- **WHEN** a screen uses `on_tap: {:remove, item.id}` inside a loop
- **THEN** each rendered row receives a tuple containing the item's resolved id

### Requirement: DSL documentation matches implemented behavior
`guides/spark_dsl.md`, `skill-generate-screen-dsl.md`, and generated component references SHALL document the supported DSL syntax and behavior accurately, including reference paths, render-time loop/condition semantics, computed attributes, shared components, and screen root semantics.

#### Scenario: Guide examples reflect tested behavior
- **WHEN** a developer follows a DSL example in `guides/spark_dsl.md` or `skill-generate-screen-dsl.md`
- **THEN** the example compiles and behaves as documented, including corrected claims about top-level screen nodes and reference paths

### Requirement: Prop values support ref-bearing expressions
Component prop values SHALL accept any Elixir expression that contains at least one attribute reference, in-scope loop variable, or `defui` argument. The expression SHALL be evaluated at render time against current assigns/bindings, with the same nil-safe ref resolution used elsewhere in the DSL. Expressions that contain no ref/loop variable/defui argument and are not already-supported literal or `compute/1` forms SHALL fail compilation with actionable guidance.

#### Scenario: Comparison expression in a prop renders
- **WHEN** a screen renders `radio selected: @plan == "starter", label: "Starter", group: "plan"`
- **THEN** compilation succeeds and `selected` is `true` only when the `plan` assign equals `"starter"` at render time

#### Scenario: Boolean and arithmetic ref expressions in props render
- **WHEN** a screen renders props such as `visible: !@hidden` and `text "n", text: @name <> "!"`
- **THEN** each prop evaluates using current assigns at render time

#### Scenario: Prop expression uses loop variable and assign
- **WHEN** a `for item <- @items` body renders `radio selected: item.id == @selected_id, group: "items"`
- **THEN** each row evaluates the expression against its own item and the current `selected_id` assign

#### Scenario: Prop expression uses defui argument
- **WHEN** a `defui` renders a prop expression that references its argument and an `@ref`
- **THEN** the expression resolves both the argument and the assign at render time

#### Scenario: Ref-free unsupported prop expression fails cleanly
- **WHEN** a prop value uses an unsupported expression with no attribute ref or loop variable such as `selected: String.upcase("x") == "Y"`
- **THEN** compilation raises a `CompileError` with a line number and suggests `compute(fn assigns -> ... end)` or an attribute reference

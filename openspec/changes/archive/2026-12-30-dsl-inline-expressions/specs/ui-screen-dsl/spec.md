# Spec Delta

## MODIFIED Requirements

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

## ADDED Requirements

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

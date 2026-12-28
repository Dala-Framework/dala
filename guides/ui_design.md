# UI Design Guide

Use this guide for practical patterns when building Dala screens with the Spark DSL.

**Related guides:** [spark_dsl.md](spark_dsl.md) (full DSL reference), [components.md](components.md) (component/prop reference), [styling.md](styling.md), [theming.md](theming.md).

## Recommended screen shape

Keep screens in three parts: **state** (attributes), **view** (screen tree), **logic** (`handle_event/3`).

```elixir
defmodule MyApp.CounterScreen do
  use Dala.Spark.Dsl

  attributes do
    attribute :count, :integer, default: 0
  end

  screen name: :counter do
    column padding: :space_md, gap: :space_sm do
      text "Count: @count", text_size: :xl
      button "Increment", on_tap: :increment
    end
  end

  def handle_event(:increment, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, :count, socket.assigns.count + 1)}
  end
end
```

## Patterns

### 1. Keep state explicit

Declare UI state as attributes with defaults so `mount/3` is generated consistently.

```elixir
attributes do
  attribute :loading, :boolean, default: false
  attribute :items, :list, default: []
  attribute :query, :string, default: ""
end
```

### 2. Use `@ref` for readable views

Use `@count` / `@query` in strings or prop positions (where supported by the DSL) to keep the view tied to state.

```elixir
text "Hello, @name"
text @query
```

### 3. Compose with small helpers

Extract repeated UI into local helpers/components.

```elixir
defp section_title(label) do
  text label, variant: :title
end
```

For reusable component trees across modules, plain map/struct builders (including `Dala.Ui.Widgets` functions) can be composed into DSL trees.

### 4. Conditional and list rendering

Use normal Elixir control flow inside the screen block.

```elixir
screen do
  if @loading do
    text "Loading..."
  else
    for item <- @items, id: item.id do
      text item.name
    end
  end
end
```

### 5. Handle events by atom

Use atom tags in `on_tap`/event props and matching `handle_event/3` clauses.

```elixir
button "Save", on_tap: :save

def handle_event(:save, _params, socket) do
  {:noreply, socket}
end
```

## Styling

Prefer theme tokens (`:space_md`, `:primary`, text variants) for consistency. Use `Dala.Style` for reusable style bundles.

```elixir
@card_style %Dala.Style{props: %{background: :surface, padding: :space_md, corner_radius: :radius_md}}

screen do
  box style: @card_style do
    text "Hello"
  end
end
```

## Common pitfalls

- **Deprecated wrapper:** avoid old `dala do ... end` top-level wrapper; use `attributes` + `screen` sections.
- **Unknown props:** invalid prop names fail compile-time verification (intentional).
- **Undeclared refs:** `@foo` with no attribute warns and renders empty.
- **Missing handlers:** event atoms without `handle_event/3` clauses produce compile warnings.

## Checklist

- [ ] Attributes have sensible defaults.
- [ ] Event atoms have matching `handle_event/3` clauses.
- [ ] Examples/snippets use current DSL syntax.
- [ ] Repeated UI is extracted into helpers/components.

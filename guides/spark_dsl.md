# Spark DSL Guide

Use this guide when building Dala screens with the declarative Spark DSL (`use Dala.Spark.Dsl` / `use Dala.Screen`).

The Spark DSL lets you define screens as **state (attributes)** + **view (screen tree)** + **logic (`handle_event/3`)**. It generates `mount/3` and `render/1` and validates props/refs/handlers at compile time against the component registry (`Dala.Ui.Component`).

**Related guides:** [components.md](components.md) (prop/component reference), [ui_design.md](ui_design.md) (patterns), [events.md](events.md) (event handling).

This guide has three parts:

1. **[Mental model](#mental-model)** — how the DSL works, in one page.
2. **[Quick start](#quick-start-your-first-screen)** and
   **[Tutorial](#tutorial-a-task-list-screen)** — build real screens step by step.
3. **[Reference](#reference)** — every feature in detail, plus compiler
   guarantees, troubleshooting, and migration.

## Mental model

A screen module has three parts:

```elixir
defmodule MyApp.CounterScreen do
  use Dala.Spark.Dsl

  # 1. STATE — what the screen remembers
  attributes do
    attribute :count, :integer, default: 0
  end

  # 2. VIEW — how the screen looks, as a function of that state
  screen name: :counter do
    column padding: 16, gap: 12 do
      text "Count: @count", text_size: :xl
      button "+", on_tap: :increment
    end
  end

  # 3. LOGIC — how events change state
  def handle_event(:increment, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, :count, socket.assigns.count + 1)}
  end
end
```

From these the DSL generates two functions you never write by hand:

| Generated | From | Does |
|-----------|------|------|
| `mount/3` | `attributes do` | Initialises every attribute to its default |
| `render/1` | `screen do` | Builds the UI node tree from current assigns |

The runtime loop is the same as Phoenix LiveView: an event arrives → your
`handle_event/3` updates assigns → changed keys trigger a re-render → the
diff engine patches only what changed on the native side. You never touch
views, adapters, or encoders.

**The compile-time contract:** every prop you pass must exist in the
component registry (`Dala.Ui.Component`) — unknown props are *compile
errors* with Did-you-mean suggestions. Every `@ref` should match a declared
attribute — undeclared ones warn. Every event atom should have a matching
`handle_event/3` clause — missing ones warn during `mix compile`.

---

## Quick start: your first screen

### Step 1 — Create the module

```elixir
# lib/my_app/screens/hello_screen.ex
defmodule MyApp.HelloScreen do
  use Dala.Spark.Dsl
end
```

`use Dala.Spark.Dsl` imports all component macros and registers the
compile-time checks. (`use Dala.Screen` also works — it delegates here and
adds the `Dala.Screen` behaviour.)

### Step 2 — Declare state

```elixir
defmodule MyApp.HelloScreen do
  use Dala.Spark.Dsl

  attributes do
    attribute :name, :string, default: "world"
  end
end
```

Each attribute becomes an assign, initialised automatically. Omitting
`default:` initialises to `nil`.

### Step 3 — Describe the UI

```elixir
  screen name: :hello do
    column padding: 24 do
      text "Hello @name!", text_size: :display
      button "Say hi", on_tap: :greet
    end
  end
```

Two syntax rules to internalise now:

- **Containers take keyword-arg props**: `column padding: 24 do ... end`.
- **Leaves take positional content + keyword props**: `text "…", text_size: :xl`.

### Step 4 — Handle the event

```elixir
  def handle_event(:greet, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, :name, "Dala")}
  end
```

Return `{:noreply, socket}`. Any assign change re-renders automatically.

### Step 5 — Register and run

```elixir
defmodule MyApp do
  use Dala.App

  def navigation(_platform) do
    screens([MyApp.HelloScreen])
    stack(:home, root: MyApp.HelloScreen)
  end
end
```

Then deploy:

```bash
mix dala.push          # BEAM-only push (fast path while iterating)
Dala.Test.screen(:"my_app_ios@127.0.0.1")   # → MyApp.HelloScreen
```

That's the whole cycle. The tutorial below adds conditionals, lists,
derived values, and reusable components on top of it.

---

## Tutorial: a task list screen

We'll build a task list with input, add/remove, and a done toggle. Each step
compiles on its own — run `mix compile` after each one.

### Step 1 — Model the state

```elixir
defmodule MyApp.TasksScreen do
  use Dala.Spark.Dsl

  attributes do
    attribute :tasks, :list, default: []
    attribute :draft, :string, default: ""
  end
end
```

Rules of thumb: collections are `:list`, form inputs mirror their text field
in a `:string`, flags are `:boolean`.

### Step 2 — Static skeleton

```elixir
  screen name: :tasks do
    safe_area do
      scroll padding: 16 do
        app_bar title: "Tasks"

        column gap: 12 do
          text "Nothing yet", text_color: :on_surface_variant
        end
      end
    end
  end
```

Nesting recipe used everywhere below: `safe_area` → `scroll` → content
`column`s. `app_bar` gives you the header for free.

### Step 3 — Render each task with `for`

Replace the placeholder column with:

```elixir
        column gap: 12 do
          if compute(fn assigns -> assigns[:tasks] == [] end) do
            empty_state icon: "checkmark.circle",
              title: "All clear",
              message: "No tasks yet — add one below"
          end

          for task <- @tasks, id: task.id do
            row gap: 12, alignment: :center do
              checkbox value: task.done,
                on_change: {:toggle_task, task.id},
                label: task.title

              icon_button icon: "trash", on_tap: {:remove_task, task.id}
            end
          end
        end
```

Notes:

- Tasks are atom-keyed maps (`%{id: 1, title: "...", done: false}`) so both
  `task.done` field access and the keyed `id: task.id` work.
- The `for` source must be an `@ref`, a literal list, or a `compute/1`
  expression — arbitrary expressions like `Enum.with_index(@items)` are not
  evaluated here.
- Handlers may be atoms **or `{atom, argument}` tuples** — the tuple arrives
  at `handle_event/3` unchanged, which is how we tell *which* row fired.
- `id: task.id` gives each row a stable identity so updates patch one row
  instead of rebuilding the list.

### Step 4 — Add the input row

Above the tasks column:

```elixir
        row gap: 8, alignment: :center do
          text_field placeholder: "New task",
            text: @draft,
            on_change: :draft_changed

          icon_button icon: "plus.circle.fill", on_tap: :add_task
        end
```

### Step 5 — Wire the handlers

```elixir
  def handle_event(:draft_changed, %{"value" => value}, socket) do
    {:noreply, Dala.Socket.assign(socket, :draft, value)}
  end

  def handle_event(:add_task, _params, socket) do
    draft = String.trim(socket.assigns.draft || "")

    if draft == "" do
      {:noreply, socket}
    else
      task = %{id: System.unique_integer([:positive]), title: draft, done: false}

      {:noreply,
       socket
       |> Dala.Socket.assign(:tasks, socket.assigns.tasks ++ [task])
       |> Dala.Socket.assign(:draft, "")}
    end
  end

  def handle_event({:toggle_task, id}, %{"value" => done}, socket) do
    tasks =
      Enum.map(socket.assigns.tasks, fn task ->
        if task.id == id, do: Map.put(task, :done, done), else: task
      end)

    {:noreply, Dala.Socket.assign(socket, :tasks, tasks)}
  end

  def handle_event({:remove_task, id}, _params, socket) do
    tasks = Enum.reject(socket.assigns.tasks, &(&1.id == id))
    {:noreply, Dala.Socket.assign(socket, :tasks, tasks)}
  end
```

Change events deliver their payload as `%{"value" => value}`; taps usually
carry an empty map unless the component sends more.

### Step 6 — Verify from your terminal

```bash
mix dala.push
```

```elixir
node = :"my_app_ios@127.0.0.1"
Dala.Test.screen(node)                    # → MyApp.TasksScreen
Dala.Test.assigns(node)                   # → %{tasks: [], draft: ""}
Dala.Test.send_message(node, :ignored)    # drive it via taps once deployed
mcp__ios_simulator__screenshot            # visual check, when layout matters
```

Prefer `Dala.Test.*` over screenshots for state questions — it reads the
BEAM directly, exact and fast.

### Step 7 — Extract repeated pieces with `defui`

The task row will grow; keep the loop readable:

```elixir
  defui task_row(task) do
    row gap: 12, alignment: :center do
      checkbox value: task.done,
        on_change: {:toggle_task, task.id},
        label: task.title

      icon_button icon: "trash", on_tap: {:remove_task, task.id}
    end
  end
```

…and collapse the call site:

```elixir
          for task <- @tasks, id: task.id do
            task_row(task)
          end
```

`defui` bodies support the full DSL. Define them **above first use**, in the
same module.

You now have every core feature in one screen. The rest of this guide is
reference material.

---

## Reference

## Attributes

```elixir
attributes do
  attribute :count, :integer, default: 0
  attribute :query, :string, default: ""
  attribute :enabled, :boolean, default: true
  attribute :ratio, :float, default: 0.5
  attribute :mode, :atom, default: :idle
  attribute :items, :list, default: []
  attribute :meta, :map, default: %{}
  attribute :token, :string            # defaults to nil
end
```

- Types: `:integer`, `:string`, `:boolean`, `:float`, `:atom`, `:list`,
  `:map`. Anything else fails compilation.
- The block generates `mount/3`; **do not define `mount/3` yourself**.
- An `attributes` block without a `screen` still compiles (useful mid-refactor).
- Assigns set outside the block (e.g. in `handle_info`) work fine — they just
  don't get automatic defaults.

### Concise declarations and validation

The type can be omitted when a literal default makes it inferable:

```elixir
attributes do
  attribute :count, default: 0           # inferred :integer
  attribute :query, default: ""          # inferred :string
  attribute :enabled, default: true      # inferred :boolean
  attribute :items, default: []          # inferred :list
  attribute :meta, default: %{}          # inferred :map
  attribute :mode, default: :idle        # inferred :atom
  attribute :token, :string              # explicit type, default nil
end
```

Literal defaults are type-checked at compile time (`attribute :count, :integer,
default: "many"` fails). Duplicate attribute/computed names and duplicate
`screen` blocks are compile errors.

### Derived values: `computed`

Declare render-time derived values inside `attributes`. They are evaluated in
declaration order on each render, so later computed values can read earlier
ones, and any assign change automatically recomputes them:

```elixir
attributes do
  attribute :price, :integer, default: 0
  attribute :qty, :integer, default: 1
  computed :subtotal, fn assigns -> assigns[:price] * assigns[:qty] end
  computed :total_label, fn assigns -> "Total: #{assigns[:subtotal]}" end
end

screen name: :cart do
  column do
    text "@total_label"
    if @subtotal > 100 do
      text "Free shipping", text_color: :success
    end
  end
end
```

Computed values are available as `@name` refs in the screen block, but are
render-only: they are not added to `socket.assigns` and are not visible inside
`handle_event/3` (read the base attributes there instead).

## The screen block

```elixir
screen name: :tasks do
  ...
end
```

- `name:` identifies the screen for navigation and debugging. Omit it and it
  is inferred: `MyApp.TasksScreen` → `:tasks` (suffixes `Screen`, `View`,
  `Page` are stripped, then snake_cased). A module without `name:` and
  without inference-friendly naming raises at compile time — name it or
  pass `name:` explicitly.
- Top-level entries become the root nodes returned by the screen's `render/1`.
  Use a container (`column`, `safe_area`, …) when you want a single root.
- Each module may contain at most one `screen` block; a second block is a
  compile error.
- The old `dala do ... end` wrapper is deprecated but still compiles.

## Containers

Props are keyword arguments on the call; children go inside `do...end`.
Prop-call style inside the block (`column do gap 8 end`) is a compile error
with a hint.

| Component | Purpose | Notable props |
|-----------|---------|---------------|
| `column` | Vertical stack (VStack) | `padding*`, `gap`, `spacing`, `background`, `corner_radius`, `fill_width/height`, `alignment`, `cross_alignment`, `on_tap` |
| `row` | Horizontal stack (HStack) | same as column |
| `box` | Overlap / ZStack, sized boxes | `width`, `height`, `min_*`, `max_*`, `alignment` |
| `scroll` | Scrollable region | `direction`, `shows_indicator`, `padding`, `background`, `on_scroll` |
| `safe_area` | Notch/home-indicator insets | `edges`, `background` |
| `modal` | Modal overlay | `visible`, `on_dismiss`, `presentation_style` |
| `bottom_sheet` | Draggable sheet | `visible`, `on_dismiss`, `drag_indicator` |
| `pressable` | Tappable wrapper | `on_press`, `on_long_press`, `disabled` |
| `card` | Elevated surface | `variant`, `elevation`, `corner_radius` |
| `grid` | Grid layout | `columns`, `gap`, `row_gap` |
| `badge` | Notification dot wrapper | `count`, `color`, `position` |
| `tooltip` | Hover/long-press hint | `text`, `position`, `visible` |

All containers accept the accessibility props (`accessibility_id`,
`accessibility_label`, …).

## Leaves

Positional first argument carries the primary content where one exists
(`text`, `button`, `icon`, `image`, `video`, `webview`); everything else is
keyword props.

```elixir
text "Title", variant: :heading          # :display :heading :title :body :caption :label :overline
text "@name", selectable: true           # user-copyable
button "Save", on_tap: :save, disabled: @busy
icon "trash", text_size: 20, on_tap: :delete
image "https://…/pic.jpg", resize_mode: :cover, corner_radius: 12
text_field text: @email, keyboard_type: :email, on_change: :email_changed
toggle value: @notifications, on_change: :toggled, text: "Notifications"   # label prop is :text
checkbox value: @agreed, on_change: :agreed, label: "I agree"              # label prop is :label
slider value: @volume, min_value: 0, max_value: 100, on_change: :volume
divider()
spacer size: 20
activity_indicator size: :large, animating: true
progress_bar progress: 0.7
list :history, data: @history, on_end_reached: :load_more, empty_text: "Nothing yet"
native_view MyChart, id: :revenue         # platform-native component
```

For the full per-component prop list (including positional args and
container/leaf category), generate the reference from the registry rather than
trusting prose:

```bash
mix dala.verify --components --markdown-output COMPONENTS.md
```

Registry notes:
- `list_item` is a container (`children` inside it); use `list_item do ... end`.
- Positional args are registry-defined (e.g. `text "..."`, `native_view MyMod`,
  `list :id`, `image "src"`). When a prop has both positional and keyword form,
  prefer the documented keyword name.
- Widget constructors and DSL share canonical normalization (variant defaults,
  `list` `data`→`items` transform, alignment aliases).

Unknown props fail the build with a suggestion, so drift between docs and
code can't hide anymore.

## State in the UI: `@ref`

Three positions:

```elixir
text "Count: @count"          # interpolated into any string prop
text "Hi @user.name"          # dot paths resolve nil-safely
button "@confirm_label"       # whole-string ref
slider value: @volume         # bare ref in any prop position
avatar src: @user.photo.url   # nested paths work in any prop position
```

- Refs resolve against the declared **attributes** (and `computed` values)
  plus the framework-provided `@safe_area` map. Dot paths walk maps/structs
  and return `nil` if an intermediate segment is missing, so `"Hi @user.name"`
  renders `"Hi "` instead of crashing when `user` is `nil`.
- A ref whose root segment matches no attribute emits a **compile warning**
  ("renders empty") — fix the typo or declare the attribute.
- Bare *variables* are rejected with a hint (`text mystery` → use
  `@mystery`). Loop variables are exempt inside their `for` block, including
  nested field paths (`item.user.name`).

## Conditional UI

```elixir
if @loading do
  activity_indicator size: :large
else
  text "Ready"
end

unless @archived do
  button "Delete", on_tap: :delete
end
```

- Conditions accept attribute refs (`@count`, `@user.active`), loop variables,
  literals, and any Elixir expression that contains at least one `@ref`, in-scope
  loop variable, or `defui` arg. This includes boolean/comparison operators
  (`and`/`or`/`not`, `&&`/`||`/`!`, `==`/`!=`/`===`/`!==`, `<`/`<=`/`>`/`>=`,
  `in`), other operators (`<>`, `+`, …), and function calls such as
  `String.starts_with?(@name, "A")`.
- Conditions are evaluated at render time per row when used inside `for`, so
  `if item.done do ... end` sees the loop item and `if @flag` sees current
  assigns.
- Ref-free expressions that are not plain literals are rejected at compile time
  with guidance — wrap them in `compute/1`.
- Branches hold full DSL content and splice into the parent's children;
  both branches are optional.

## Lists

```elixir
for item <- @items do
  text item.label
end

# Elixir-style filters omit rows that don't match
for item <- @items, item.done do
  text item.label
end

for item <- @items, item.score >= @threshold do
  text item.label
end

for item <- @items, id: item.id do
  task_row(item)
end

# Nested loops capture outer bindings
for group <- @groups do
  for item <- group.items do
    text item.user.name
    text group.name
  end
end
```

- Inside the block, the loop variable is usable directly (`text item`) and
  nested field paths work (`item.user.name`) on atom-keyed maps/structs.
- **Key your loops** (`id:`) whenever rows change independently — keyed rows
  get stable ids so the diff engine patches individual rows instead of
  rebuilding the list. Keys can be dotted loop paths (`id: item.meta.id`),
  refs (`id: @selected`), or `compute/1`.
- Filters are any expression after the generator (or `if: expr`); they can
  reference the loop variable, outer loop bindings, and `@ref`s.
- The `<-` source must be an `@ref`, a literal list, or a `compute/1`
  expression; arbitrary expressions are not evaluated.
- Nested loops capture outer loop variables; multiple generators in one
  `for` and unsupported options (`into:`, `uniq:`, `reduce:`) are compile
  errors instead of being silently ignored.

## Reusable pieces: `defui`

```elixir
defui stat_card(label, value) do
  card padding: 16 do
    column gap: 4 do
      text label, variant: :caption
      text value, variant: :title
    end
  end
end

screen name: :dashboard do
  column gap: 12 do
    stat_card("Revenue", "$12.4k")
    stat_card("Users", "1,203")
  end
end
```

Rules:

- `defui` may be defined above **or below** its call sites in the same module;
  call sites are resolved at compile time (arity and unknown names checked).
- Positional args only; wrong arity fails compilation with the expected arity.
- Bodies see caller `@ref`s and the full DSL; params work in nested loops and
  conditions (`for item <- heading.items do text item end`).
- Event atoms referenced inside a `defui` body participate in missing/unused
  handler verification.

### Shared components

Define components once in a component module and import them into screens:

```elixir
defmodule MyApp.Components do
  use Dala.Spark.Components

  defui stat_card(label, value) do
    card padding: 16 do
      column gap: 4 do
        text label, variant: :caption
        text value, variant: :title
      end
    end
  end
end

defmodule MyApp.DashboardScreen do
  use Dala.Spark.Dsl, components: [MyApp.Components]

  screen name: :dashboard do
    column gap: 12 do
      stat_card("Revenue", "$12.4k")
      stat_card("Users", "1,203")
    end
  end
end
```

Component modules may import other component modules with
`use Dala.Spark.Components, components: [...]`; circular imports fail
compilation. Arity checks and handler verification cover imported components.

## Inline ref expressions

Simple ref-bearing expressions work directly in prop values (no `compute/1` wrapper):

```elixir
radio selected: @plan == "starter", on_select: :plan_starter, label: "Starter", group: "plan"
button "Go", disabled: @count == 0, on_tap: :go
text @name <> "!"
```

Any Elixir expression containing at least one `@ref`, in-scope loop variable,
or `defui` arg is evaluated at render time against current assigns/bindings.
This works in prop values, `if`/`unless` conditions, and `for` filters/ids.

## Derived values: `compute/1`

Use `compute/1` for ref-free or complex logic that can't be expressed as a
ref-bearing expression:

```elixir
text text: compute(fn assigns ->
      case assigns[:score] do
        nil -> "—"
        s -> "#{s} pts"
      end
    end),
  text_color: compute(fn assigns -> (assigns[:score] || 0) > 50 && :success || :error end)
```

It runs with live assigns at render time. For values reused across multiple
props or rows, prefer a `computed` attribute.

## Events

```elixir
button "Save", on_tap: :save                     # → handle_event(:save, params, socket)
icon_button on_tap: {:delete, id}                # → handle_event({:delete, id}, params, socket)
text_field on_change: :email_changed             # → %{"value" => value} in params
```

Canonical shapes:

| Event | Handler head |
|-------|--------------|
| Tap-style | `handle_event(:save, _params, socket)` |
| Parameterised tap | `handle_event({:delete, id}, _params, socket)` |
| Value change | `handle_event(:email_changed, %{"value" => v}, socket)` |

Legacy `{:change, tag, value}` tuples are translated internally by
`Dala.Event.Bridge`; new code matches the forms above. Missing clauses warn
at compile time and raise loudly at runtime if actually triggered.

Navigation actions return from handlers:

```elixir
def handle_event(:open, _p, socket),
  do: {:noreply, Dala.Socket.push_screen(socket, MyApp.DetailScreen, %{id: 7})}

def handle_event(:back, _p, socket),
  do: {:noreply, Dala.Screen.pop_screen(socket)}
```

## Live data: PubSub

```elixir
pubsub do
  subscribe "chat:room:123", on_message: :handle_chat, pubsub: MyApp.PubSub
end

def handle_chat({:message, text}, socket) do
  messages = socket.assigns.messages ++ [text]
  {:noreply, Dala.Socket.assign(socket, :messages, messages)}
end
```

Subscriptions attach on mount and detach on terminate, and only declared topics
are routed to their handler (unrelated messages are not forwarded).

Options:

- `:pubsub` — PubSub instance name (defaults to `Dala.PubSub`)
- `:delivery` — `:raw` (default; handler receives the legacy raw message shape
  from `Dala.PubSub.broadcast/3`) or `:envelope` (handler receives
  `%Dala.Message{}` from `Dala.PubSub.publish/4-5`)

```elixir
pubsub do
  subscribe {:chat, "room:123"},
    on_message: :handle_chat,
    pubsub: MyApp.PubSub,
    delivery: :envelope
end

def handle_chat(%Dala.Message{event: :message, payload: text}, socket) do
  {:noreply, Dala.Socket.assign(socket, :last_message, text)}
end
```

See `guides/message_bus.md` for the canonical envelope contract.

## Compile-time guarantees

| You write | You get | Level |
|-----------|---------|-------|
| Prop not in the component's registry list | `unknown prop :weight on :text. Did you mean :font_weight?` | **Error** (build fails) |
| Prop-call inside a container (`column do gap 8 end`) | `:gap is a prop of :column … pass it as a keyword argument` | **Error** |
| Unknown component name | `Unknown component :buttn …` | **Error** |
| Ref-free expression in prop/condition (no `@ref`/loop/defui arg) | guidance to use a ref or wrap in `compute/1` | **Error** |
| Unsupported `for` clause (multiple generators, `into:`, unknown option) | actionable message naming supported options | **Error** |
| Duplicate `screen` block or duplicate attribute | error naming the conflict | **Error** |
| Attribute type outside the seven allowed | invalid-type message | **Error** |
| `@typo` not among declared attributes | `@typo is not a declared attribute … renders empty` | Warning |
| `on_tap: :nope` with no clause | missing-handler message after compile | Warning |
| `handle_event(:x)` never referenced from UI | unused-handler info | Info |

Line numbers point at the offending line. Diagnostics include module/screen context, source `file:line` when available, component path (e.g. `screen > column > text`), and a fix hint when one can be determined. `mix dala.verify --dsl` re-runs
everything post-compile (`--strict` fails CI on warnings);
`mix dala.verify --components` prints the catalogue.

## Troubleshooting

| Symptom | Cause | Fix |
|---------|-------|-----|
| Screen shows nothing | `start_root` error swallowed, or every top-level node dropped | Pattern-match `{:ok, _} = Dala.Screen.start_root(...)`; run `mix dala.verify --dsl` |
| Text shows blank where data should be | Undeclared `@ref` | Check the compile warning; declare the attribute |
| Toggle/input doesn't show current value | Wrong prop name (`value:` vs `text:`) | Registry-checked now — read the compile error |
| Changes don't re-render | Handler returned `socket` unwrapped, or assigned nothing | Return `{:noreply, socket}`; assign via `Dala.Socket.assign/3` |
| Whole list rebuilds on each keystroke | Unkeyed `for` | Add `id: item.id` |
| Old syntax errors after upgrade | Pre-strictness examples (`dala do`, prop-calls) | Follow the Migration section |

## Migration from manual screens

1. Swap `use Dala.Screen` → `use Dala.Spark.Dsl` (or keep it; both include the DSL).
2. Move each `Dala.Socket.assign(socket, key, default)` in `mount/3` to an
   `attribute :key, :type, default: ...` line; delete `mount/3`.
3. Translate the widget-tree calls in `render/1` into `screen do` syntax;
   delete `render/1`.
4. Keep `handle_event/3` and `handle_info/2` as-is.

### Before

```elixir
defmodule MyApp.Counter do
  use Dala.Screen

  def mount(_params, _session, socket) do
    {:ok, Dala.Socket.assign(socket, :count, 0)}
  end

  def render(assigns) do
    Dala.Ui.Widgets.column([padding: :space_md, gap: :space_sm], [
      Dala.Ui.Widgets.text(text: "Count: #{assigns.count}"),
      Dala.Ui.Widgets.button(text: "Increment", on_tap: :increment)
    ])
  end

  def handle_event(:increment, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, :count, socket.assigns.count + 1)}
  end
end
```

### After

```elixir
defmodule MyApp.Counter do
  use Dala.Spark.Dsl

  attributes do
    attribute :count, :integer, default: 0
  end

  screen name: :counter do
    column padding: :space_md, gap: :space_sm do
      text "Count: @count"
      button "Increment", on_tap: :increment
    end
  end

  def handle_event(:increment, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, :count, socket.assigns.count + 1)}
  end
end
```

## App integration

Register screens once; `screens/1` validates them at compile time:

```elixir
def navigation(_platform) do
  screens([MyApp.HelloScreen, MyApp.TasksScreen])
  stack(:home, root: MyApp.HelloScreen)
end
```

Tabbed shells combine stacks under `tab_bar/1`; drawers under `drawer/1`.

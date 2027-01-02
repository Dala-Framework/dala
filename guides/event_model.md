# Event Model

Use this guide to understand Dala's canonical event envelope, addressing, and routing rules.

**Scope:** conceptual contract. For day-to-day usage examples see [events.md](events.md). For current prop support see [event_audit.md](event_audit.md).

How events flow from widgets, gestures, and lifecycle observers back to your
Elixir code. This document is the contract: native producers conform to it,
renderers map onto it, and user code reads it.

## TL;DR

- One canonical envelope: `{:dala_event, %Dala.Event.Address{}, event, payload}`
  (screens and `Dala.Ui.NativeView` components receive it through
  `handle_event/4` or the `handle_info/2` fallback)
- Every event has a **target** — a pid the framework delivers to
- Default target: nearest stateful ancestor (component or screen)
- Override at registration with `target:` — accepts any pid, registered atom,
  `{:via, Registry, key}`, `:screen`, `:parent`, or `{:component, id}`
  (named ancestor or active component on the containing screen)
- Targets are **static at init**, never re-bound at runtime
- Stateful components own events inside their subtree; stateless components
  are transparent to event routing
- IDs accept any non-pid term (atom, binary, integer, tuple, …); prefer atoms
  for compile-time-known IDs and binaries for data-derived ones
- Process-to-process traffic beyond widget events uses the canonical
  `%Dala.Message{}` contract — see [`message_bus.md`](message_bus.md). UI event
  envelopes convert losslessly with `Dala.Message.from_event/1` and
  `Dala.Message.to_event/1`.

## Address

```elixir
%Dala.Event.Address{
  screen:         atom() | pid(),    # screen module identifier
  component_path: [id()],            # [] if rooted at screen
  widget:         atom(),            # framework-defined: :button, :text_field, :list, ...
  id:             id(),              # user-supplied widget id
  instance:       id() | nil,        # repeating-widget key (list row index, grid cell)
  render_id:      pos_integer()      # monotonic counter for stale-detection
}

@type id :: atom() | binary() | integer() | float() | tuple() | map() | list()
```

### Why each field

- `screen` and `component_path` together identify the *scope of state* the
  widget belongs to. Resolved to a delivery pid at event time.
- `widget` is the kind of thing that fired: `:button`, `:text_field`, `:list`,
  `:swipe_gesture`. Always an atom — vocabulary is finite, framework-defined.
- `id` is whatever the user wrote in props (`id: :submit`, `id: "user:42"`).
  This is the human-meaningful name.
- `instance` distinguishes events from a repeating widget (list row 47 vs row
  48 with the same `id`). `nil` for non-repeating widgets.
- `render_id` lets handlers detect events from previous render generations
  (slow user, fast re-render) and ignore them.

### ID types

Anything pattern-matchable. Recommendations:

| Type | Use for | Notes |
|---|---|---|
| Atom | Compile-time-known IDs (`:save`, `:cancel`) | ✅ Cheap, fast, idiomatic |
| Binary | Data-derived IDs (`"contact:1234"`, UUIDs) | ✅ Default for dynamic IDs |
| Integer | Indices, numeric DB IDs | ✅ Cheap |
| Tuple | Compound keys (`{:user, 42}`) | ✅ Composable |
| Float | (technically allowed) | ⚠️ Float equality is fuzzy |
| Map / list | Structural keys | ⚠️ Heavy — hashed every event |
| pid / ref / fun | (forbidden) | ❌ Doesn't serialize, doesn't survive distribution |

**Atom-exhaustion warning.** Atoms are not garbage-collected. *Never* convert
a runtime string to an atom for use as an ID — `String.to_atom/1` on user data
will leak until the BEAM hits the atom table limit (default 1,048,576) and
crashes hard. Use binaries for data-derived IDs. The framework will lint for
this in dev mode.

### Component targets

`target: {:component, id}` first searches the widget's stateful ancestor chain.
If no ancestor has that id, it resolves the active component with `{screen_pid,
id}` through `Dala.Ui.NativeView.Registry` at render time (active
`Dala.Ui.NativeView` components on the containing screen; ids are unique per
screen across modules). A missing component skips the event binding, and an
unmounted target pid is dropped with a debug log instead of crashing the
screen.

Events addressed to a component are delivered as the same canonical envelope
`{:dala_event, %Address{}, event, payload}`. `Dala.Ui.NativeView` components
handle them through the optional `handle_event/4` callback:

```elixir
def handle_event(%Dala.Event.Address{} = address, event, payload, socket) do
  {:noreply, socket}
end
```

Components without `handle_event/4` receive the envelope through
`handle_info/2`. Native component string events continue to use the existing
`handle_event/3` callback (`handle_event("segment_tapped", payload, socket)`)
and are unchanged by canonical event targeting. Any state update in either
path sends `{:component_changed, id, module}` to the owner screen so the
screen re-renders and native component props refresh.

## Stateful vs stateless components

Inspired directly by Phoenix.LiveView's split:

|  | Stateless | Stateful |
|---|---|---|
| Implementation | Plain function: `(assigns) → render_tree` | `Dala.Event.Component` (a GenServer) |
| State | None | Own assigns |
| Event handling | None — events pass through | Receives events for its subtree |
| Lifecycle | None | `mount`, `update`, `terminate` |
| Use for | Layout helpers, presentation | Behaviour encapsulation, repeating-item containers |
| Examples | `card`, `avatar`, `tag_pill` | `Dala.List`, `Dala.Form`, `Dala.DatePicker` |

**Rule:** events fired inside a stateless component's subtree resolve as if the
stateless component weren't there. Only stateful components appear in
`component_path`.

## Typed widget interaction behavior

Native renderers treat node props as the source of truth for controlled widgets:

- Programmatic prop updates synchronize visible widget state (text, toggle/switch, checkbox/radio, slider, dropdown, segmented/tab selection, date/time pickers, progress).
- Focused text/search inputs keep the local draft during unrelated renders; unfocused fields apply programmatic value updates.
- Disabled controls do not emit interaction events.
- User actions emit one canonical typed event with the matching value/kind (`change`/`select`/`tap`/`submit`/focus/blur as declared by the node's event bindings).
- iOS and Android resolve the same typed tag-25 scalar values and event binding ids from the v5 protocol; unknown component kinds fall back safely instead of crashing.

## Routing

### Default — nearest stateful ancestor

```
button(label: "Save")           # inside MyApp.CheckoutForm (stateful)
                                # which is inside MyScreen
→ resolves to: MyApp.CheckoutForm's pid
```

Resolved at **render time**, not event time. The renderer walks up the tree,
finds the first stateful ancestor, registers the tap with that ancestor's pid.
No runtime bubbling.

### Explicit target

```elixir
button(label: "Save", target: :screen)
button(label: "Pause", target: MyApp.AudioPlayer)
button(label: "Use", target: {:component, :outer_form})
button(label: "Sync", target: {:via, Registry, {:workers, "sync"}})
```

| Form | Resolves to | Validity |
|---|---|---|
| `:parent` | Nearest stateful ancestor | Always (= default) |
| `:screen` | The containing screen pid | Always |
| `{:component, id}` | Named ancestor component, else active component with `id` on the containing screen | Resolved at render time; missing/unmounted target is skipped |
| atom | Registered process by that atom | Best-effort |
| pid | That pid | Best-effort |
| `{:via, mod, key}` | Whatever `mod` resolves it to | Best-effort |

**No runtime mutation.** Once the widget is registered, its target is fixed
until the widget unmounts. To change behavior dynamically, have the target
re-dispatch based on its own state.

### In-tree vs external targets

In-tree targets (`:parent`, `:screen`, `{:component, _}`) get framework
guarantees:

- Render-id staleness check (drop events from prior render generations)
- Auto-cleanup on screen/component teardown
- Tracing integrates with the view tree

External targets (registered atom, pid, `:via` tuple) are best-effort:

- No staleness check (target's lifecycle is its own concern)
- No auto-cleanup tied to view (user owns the GenServer's lifecycle)
- If target dies or isn't registered: log + drop
- Same envelope shape — recipient pattern-matches what it cares about

## Event delivery

Native UI events enter Elixir as `{:dala_native_event, reg_id, event_kind, payload}` and are resolved through the screen's current `Dala.Ui.EventRegistry`. The default screen contract delivers the canonical envelope to `handle_event/4`:

```elixir
def handle_event(%Dala.Event.Address{} = address, event, payload, socket) do
  # ...
end
```

`Dala.Event.dispatch/4` (also used for external targets) delivers:

```elixir
{:dala_event, %Dala.Event.Address{...}, event :: atom(), payload :: term()}
```

Examples:

```elixir
# Button tap
{:dala_event, %Address{widget: :button, id: :save}, :tap, nil}

# Text field change
{:dala_event, %Address{widget: :text_field, id: :email}, :change, "user@example.com"}

# List row selection
{:dala_event, %Address{widget: :list, id: :contacts, instance: 47}, :select, nil}

# Long press
{:dala_event, %Address{widget: :button, id: :avatar}, :long_press, %{duration_ms: 850}}

# Swipe
{:dala_event, %Address{widget: :card, id: "contact:42"}, :swipe, %{direction: :left, distance: 120}}
```

A handler matches whatever it cares about:

```elixir
def handle_event(%Address{widget: :button}, :tap, _, socket) do ...
def handle_event(%Address{id: :save}, :tap, _, socket) do ...
def handle_event(_addr, :tap, _, socket) do ...    # any tap
```

## The 1000-row pattern

Lists own their row events. The screen sees only semantic events.

```elixir
# Dala.List is a stateful component. It receives row taps, renders 1000 rows
# without 1000 processes (rows are data, not components — unless rows
# themselves are stateful, see below).

# Inside Dala.List:
def handle_event(%Address{widget: :list_row, instance: index}, :tap, _, state) do
  # Decide whether the screen needs to know.
  # Maybe maintain selection state internally:
  state = %{state | selected: index}
  # Maybe escalate:
  send_to_parent(state, :row_selected, index)
  {:noreply, state}
end

# Screen sees:
def handle_event(_addr, :row_selected, index, socket) do
  contact = Enum.at(socket.assigns.contacts, index)
  ...
end
```

**Rows that are themselves stateful components** (e.g. each row is a
swipeable card with its own dropdown) have their own pids, but must have
**stable IDs derived from the data**, not from render position:

```elixir
component(MyApp.ContactCard, id: contact.id, contact: contact)  # ✅
component(MyApp.ContactCard, id: index, contact: contact)       # ❌ identity moves on reorder
```

This is the same invariant Phoenix uses for `phx-update="stream"`.

## Stale events

Render-id is a screen-level monotonic counter. Each render bumps it. When
events fire, they carry the render-id at which the widget was registered.

```elixir
def handle_event(addr, _event, _payload, socket) do
  if addr.render_id == socket.__dala__.render_id do
    # current generation — handle normally
  else
    # stale — log and drop
  end
end
```

The framework does this check automatically for in-tree targets. External
targets receive events with the original `render_id` and can choose to ignore
or honor it.

## Lifecycle interactions

| Situation | What happens |
|---|---|
| Screen pops while event is in flight | Native handle invalidated; native side drops new events. In-flight event arrives at dead pid → silently dropped. |
| Component unmounted before event delivery | Same — dead pid, dropped. Logged in dev. |
| External target dies | `enif_send` succeeds (it's async); message goes to the void. No error. |
| Hot code reload | Address atoms still match; closures inside handlers pick up new code on next call. |

## Migration plan

Native delivery migrated in protocol v5:

| Shape | New shape | Status |
|---|---|---|
| `register_tap({pid, tag})` → `{:tap, tag}` | `{:dala_native_event, reg_id, kind, payload}` → canonical `{:dala_event, addr, :tap, _}` | Default native path; `reg_id` bindings are generation-scoped and diffed via `update_events` |
| `register_change` → `{:change, tag, value}` | canonical `{:dala_event, addr, :change, value}` | Default native path (string/bool/double typed FFI senders) |
| `Dala.List` row tap tag `{:list, id, :select, index}` | canonical `{:dala_event, addr(:list, id, instance: index), :select, nil}` | Default; opt-in legacy shim restores `handle_info({:select, id, index})` |
| Gestures, scroll, IME composition | canonical `{:dala_event, addr, event, payload}` | Encoded as per-node event bindings and wired on iOS/Android |
| Legacy `handle_event/3` (`:tag`, `{:change, tag, value}`) | opt-in compatibility shim | Enable per screen with `use Dala.Screen, event_delivery: :legacy`; never delivered alongside canonical |

## Test ergonomics

```elixir
# Send a synthetic event without going through native:
Dala.Event.Test.send(addr, :tap, nil)

# Match a delivered event in test process inbox:
assert_receive {:dala_event, %Address{widget: :button, id: :save}, :tap, _}
```

## Tracing

```elixir
# Subscribe to ALL events for debugging:
Dala.Event.trace(:all)

# Or filter:
Dala.Event.trace(fn addr -> addr.widget == :list end)

# Returns a stream of events; useful in IEx during development.
```

## What this document doesn't cover

- High-frequency event throttling configuration lives with the component props;
  the wire payload shape is defined in `guides/events.md` and `guides/binary_protocol.md`.
- Multi-stage session aggregation (drag-and-drop) beyond the documented scroll /
  drag / composition payloads.


## Related guides

- [events.md](events.md)
- [event_audit.md](event_audit.md)
- [message_bus.md](message_bus.md)

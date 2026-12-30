# Message Bus & Process Messaging Contract

Use this guide for process-to-process message bus patterns in Dala and how they relate to UI events.

Dala uses one canonical message contract for communication between UI
processes (screens and components) and non-UI processes (services, workers,
device/platform event sources). This guide covers the envelope, validation,
typed topics, dispatch, native/device ingress, tracing, and internal framework
messages.

## Canonical envelope

Every contract message is a `%Dala.Message{}` carried in a mailbox as:

```elixir
{:dala_message, %Dala.Message{...}}
```

Fields:

| Field | Type | Required | Notes |
|---|---|---|---|
| `version` | `1` | no (default `1`) | Contract version |
| `kind` | `:ui_event \| :device \| :platform \| :pubsub \| :dispatch \| :internal` | yes | Message category |
| `source` | `%Dala.Message.Source{}` | yes | Sender identity (`:ui`, `:service`, `:native`, `:device`) |
| `channel` | binary legacy topic or `{namespace, key}` | yes | Typed topic; `key` cannot be a pid/ref/fun |
| `event` | atom | yes | Event name |
| `payload` | any term | no (default `nil`) | Opaque payload |
| `meta` | map | no (default `%{}`) | Optional metadata (`:correlation_id`, `:reply_to`, etc.) |

Build and validate with `Dala.Message.new/1` (returns `{:ok, message}` or
`{:error, reason}`) or `Dala.Message.new!/1` (raises `ArgumentError`). Missing
or malformed fields are rejected and never converted to atoms.

```elixir
{:ok, message} =
  Dala.Message.new(
    kind: :dispatch,
    source: [kind: :service, id: MyApp.Worker],
    channel: {:worker, :sync},
    event: :started,
    payload: %{id: 42},
    meta: %{correlation_id: "c-1"}
  )

{:ok, envelope} = Dala.Message.wrap(message)
# => {:ok, {:dala_message, %Dala.Message{...}}}
```

`Dala.Message.Source.new/1` validates source structs directly:

```elixir
{:ok, source} = Dala.Message.Source.new(kind: :service, id: MyApp.Worker)
```

### Helpers

```elixir
Dala.Message.envelope?({:dala_message, message})   # => true
Dala.Message.valid?(message)                        # => true
Dala.Message.unwrap({:dala_message, message})       # => {:ok, message}
Dala.Message.match?(message, kind: :dispatch, event: :started)
Dala.Message.match?(message, source: [kind: :service])
Dala.Message.to_map(message)
Dala.Message.format(message)
```

`Dala.Message.validate_topic/1` accepts legacy binary topics and typed
`{namespace, key}` tuples; `Dala.Message.topic/2` builds and validates a typed
topic.

```elixir
:ok = Dala.Message.validate_topic("chat:room:123")
{:ok, {:room, "123"}} = Dala.Message.topic(:room, "123")
```

## UI event interoperability

Existing UI events keep their wire/mailbox shape:

```elixir
{:dala_event, %Dala.Event.Address{}, event, payload}
```

Convert them losslessly with `Dala.Event` addresses preserved in metadata:

```elixir
event = {:dala_event, address, :tap, %{x: 1}}

{:ok, message} = Dala.Message.from_event(event)
# message.kind == :ui_event
# message.meta.address == address
# message.payload == %{x: 1}

{:ok, ^event} = Dala.Message.to_event(message)
```

Non-event terms return `{:error, :not_an_event}` and are not misclassified.
`Dala.Event.dispatch/4` behavior and `Dala.Event.Trace` event envelopes are
unchanged.

## Native and device normalization

`Dala.Message.Ingress` classifies native/device messages at the Elixir boundary
into canonical envelopes without touching the native wire payloads:

| Legacy shape | Envelope |
|---|---|
| `{:dala_device, event[, payload]}` | kind `:device`, channel `{:device, :lifecycle}` |
| `{:dala_device_ios, event[, payload]}` | kind `:device`, channel `{:device, :ios}` |
| `{:dala_device_android, event[, payload]}` | kind `:device`, channel `{:device, :android}` |
| `{:camera, :photo, payload}`, `{:camera, :cancelled}` | kind `:platform`, channel `{:platform, :camera}` |
| `{:photos, :picked, items}`, `{:files, :picked, items}` | `{:platform, :photos}` / `{:platform, :files}` |
| `{:audio, :recorded, payload}`, `{:audio, :error, reason}` | `{:platform, :audio}` |
| `{:storage, :saved_to_library, path}`, `{:storage, :error, op, reason}` | `{:platform, :storage}` |
| `{:scan, :result, payload}` | `{:platform, :scan}` |
| `{:permission, capability, result}` / `{:permission_result, ...}` | `{:platform, :permissions}` |
| `{:location, map}`, `{:motion, map}` | `{:platform, :location}` / `{:platform, :motion}` |
| `{:biometric, status}`, `{:nfc, event, payload}` | `{:platform, :biometric}` / `{:platform, :nfc}` |
| `{:webview, event, payload}`, `{:alert, action}` | `{:platform, :webview}` / `{:platform, :alert}` |
| `{:notification, map}`, `{:push_token, platform, token}` | `{:platform, :notifications}` |
| `{:settings, :changed, {k, v}}`, `{:linking, :url, url}` | `{:platform, :settings}` / `{:platform, :linking}` |
| `{:bluetooth, event, payload}`, `{:wifi, event, payload}` | `{:platform, :bluetooth}` / `{:platform, :wifi}` |
| `{:clipboard, :ok, text}`, `{:clipboard, :empty}` | `{:platform, :clipboard}` |
| `{:dala_file_result, event, sub, json}` | decoded safely, then classified |
| `{:dala_launch_notification, json}` | decoded to notification, then `{:platform, :notifications}` |

Unknown terms pass through unchanged (`:passthrough`). JSON wrappers are
decoded with `String.to_existing_atom/1` semantics so malformed/unknown strings
never create atoms, and malformed JSON falls back safely.

```elixir
alias Dala.Message.Ingress

{:ok, %Dala.Message{} = envelope} =
  Ingress.classify({:camera, :photo, %{path: "/tmp/photo.jpg"}})

envelope.channel  # => {:platform, :camera}
envelope.event    # => :photo
envelope.payload  # => %{path: "/tmp/photo.jpg"}

{:ok, legacy, envelope} =
  Ingress.normalize({:dala_file_result, "camera", "photo", ~s([{"path":"/tmp/p.jpg"}]))}
# legacy == {:camera, :photo, %{path: "/tmp/p.jpg"}}
```

### Screen delivery modes

Screens receive legacy tuple shapes by default (fully backward compatible).
Opt in per screen for canonical envelope delivery:

```elixir
use Dala.Screen, message_delivery: :envelope

def handle_info({:dala_message, %Dala.Message{} = message}, socket) do
  {:noreply, Dala.Socket.assign(socket, :last_message, message)}
end
```

- `:legacy` (default): handler receives the legacy tuple (JSON wrappers are
  decoded to their existing tuple shapes before delivery).
- `:envelope`: handler receives only `{:dala_message, %Dala.Message{}}`.
- Each delivery chooses exactly one shape; a message is never delivered in both.
- Unknown raw messages and UI events pass through unchanged in either mode.
- Internal framework messages (below) are handled before user handlers in mode
  either way.

Screens and components may also implement the optional `handle_message/2`
callback. When exported, canonical `%Dala.Message{}` envelopes are delivered
to `handle_message/2` (unwrapped) and never also to `handle_info/2`; callbacks
without it keep `handle_info/2` delivery:

```elixir
def handle_message(%Dala.Message{event: :refresh} = message, socket) do
  {:noreply, Dala.Socket.assign(socket, :last_message, message)}
end
```

Components use the same callback contract. A component with
`handle_message/2` receives canonical envelopes directly; one without it keeps
`handle_info/2` delivery in both legacy and envelope modes:

```elixir
defmodule MyApp.ChartComponent do
  use Dala.Ui.NativeView

  def handle_message(%Dala.Message{event: :refresh} = message, socket) do
    {:noreply, Dala.Socket.assign(socket, :last_message, message)}
  end

  # Native/device messages in legacy mode still arrive here as legacy tuples.
  def handle_info(message, socket), do: {:noreply, socket}
end
```

In both callback paths, returning `{:noreply, socket}` or `{:reply, _, socket}`
sends `{:component_changed, id, module}` to the owner screen so the component
re-renders and native props refresh. Components with
`use Dala.Ui.NativeView, message_delivery: :envelope` classify native/device
inputs at ingress into canonical envelopes before choosing `handle_message/2`
or `handle_info/2`.

Device fan-out subscriptions also support opt-in envelope delivery alongside
the existing raw tuples:

```elixir
Dala.Device.Device.subscribe(:all, delivery: :envelope)
Dala.Device.Ios.subscribe(delivery: :envelope)
Dala.Device.Android.subscribe(delivery: :envelope)
# or use default categories with options:
Dala.Device.Device.subscribe(delivery: :envelope)
```

## PubSub

`Dala.PubSub` supports legacy raw delivery and opt-in contract delivery on the
same instance and topic. Start an instance as before:

```elixir
{Dala.PubSub, name: MyApp.PubSub}
```

### Legacy raw path (unchanged)

```elixir
Dala.PubSub.subscribe(MyApp.PubSub, "chat:room:1")
Dala.PubSub.broadcast(MyApp.PubSub, "chat:room:1", {:message, "hi"})
# handler receives {:message, "hi"}
```

### Contract envelope path (opt-in)

Use typed topics `{namespace, key}` (or binary topics) and `delivery: :envelope`:

```elixir
Dala.PubSub.subscribe(MyApp.PubSub, {:chat, "room:1"}, delivery: :envelope)

{:ok, %Dala.Message{} = message} =
  Dala.PubSub.publish(MyApp.PubSub, {:chat, "room:1"}, :message, "hi")

# envelope subscriber receives:
{:dala_message, %Dala.Message{
  kind: :pubsub,
  channel: {:chat, "room:1"},
  event: :message,
  payload: "hi",
  source: %Dala.Message.Source{kind: :service, id: :pubsub}
}}
```

Publish options: `:source`, `:source_id`, `:meta`, and `:from` (pid to
exclude). Raw and envelope subscribers can share a topic: `broadcast/3`
delivers raw terms only to raw subscribers, while `publish/4-5` delivers
envelopes only to envelope subscribers. Invalid topics, delivery modes, or
events return `{:error, reason}` and do not register or deliver.

Migration: add envelope subscribers alongside existing raw ones, publish
contract messages for new work, then migrate handlers incrementally. Dead
subscribers are cleaned up automatically by the Registry.

### Spark DSL

```elixir
pubsub do
  subscribe "chat:room:1", on_message: :handle_chat, pubsub: MyApp.PubSub
  subscribe {:chat, "room:2"},
    on_message: :handle_chat_envelope,
    pubsub: MyApp.PubSub,
    delivery: :envelope
end
```

Raw subscriptions invoke the handler with the original message shape; envelope
subscriptions invoke it with `%Dala.Message{}`. Only declared topics are
routed, and subscriptions detach when the screen terminates.

## Dispatch

### Screen targets (UI ↔ UI and non-UI → UI)

`Dala.Screen.Manager.dispatch/2` (also exposed as
`Dala.Screen.Screen.dispatch/2`) addresses screens by id, name, or pid.

Raw terms keep the legacy behavior:

```elixir
:ok = Dala.Screen.Manager.dispatch(:home, {:update, data})
```

Contract messages are validated and delivered as `{:dala_message, message}`:

```elixir
{:ok, message} =
  Dala.Message.new(
    kind: :dispatch,
    source: [kind: :service, id: MyApp.Worker],
    channel: {:worker, :sync},
    event: :completed,
    payload: %{count: 3}
  )

:ok = Dala.Screen.Manager.dispatch(:home, message)
```

Errors are deterministic: `{:error, :not_found}` for an unknown id/name/pid,
`{:error, :dead_target}` for a registered pid that is no longer alive (stale
ETS entries are cleaned up best-effort), and validation errors (for example
`{:error, {:invalid_event, nil}}`) without delivering. Terminated screens are
unregistered and no longer addressable.

The public facade is `Dala.Screen.dispatch/2` (delegating to
`Dala.Screen.Screen.dispatch/2`), which accepts the same identifiers and raw
terms or canonical messages. For ergonomic sending, use
`Dala.Screen.send_message/3-4`:

```elixir
# From a screen process the source defaults to its registered :ui identity.
:ok = Dala.Screen.send_message(:home, :refreshed, %{count: 3})
:ok = Dala.Screen.send_message(0, :refreshed, %{count: 3}, channel: {:home, :updates})

# Override source / metadata (reply_to and correlation_id merge over meta):
:ok =
  Dala.Screen.send_message(:home, :ping, %{n: 1},
    source: [kind: :service, id: MyApp.Worker],
    reply_to: self(),
    correlation_id: "c-1"
  )
```

`Dala.Screen.send_message/3-4` builds a `:dispatch` message whose channel
defaults to `{:screen, :dispatch}` and returns `:ok` or a validation/lookup
error (`{:error, :not_found}` / `{:error, :dead_target}`) without delivery.

### Screen ↔ component targets

Mounted `Dala.Ui.NativeView` components receive a `Dala.Socket` carrying their
owner screen pid and component id. Read them with
`Dala.Socket.screen_pid(socket)` and `Dala.Socket.component_id(socket)` (also
present in `socket.__dala__`) in `mount/2` and any handler. Component ids must
be unique per screen across component modules; duplicate registration raises
`ArgumentError`.

From a component, `Dala.Component.emit/3-4` dispatches a canonical message to
the owner screen by default, or to `opts[:target]` (including
`{:screen, identifier}`):

```elixir
def handle_message(%Dala.Message{event: :refresh} = message, socket) do
  payload = message.payload

  # defaults: source ui/component_id/self(), channel {:component, component_id},
  # target = socket's owner screen_pid
  :ok = Dala.Component.emit(socket, :chart_emitted, %{value: payload.value})

  {:noreply, Dala.Socket.assign(socket, :last_value, payload.value)}
end
```

From a screen (or any process that knows the screen pid), send a canonical
message to an active component by id with
`Dala.Component.send_message/4-5`:

```elixir
# Source defaults to the caller identity (screen -> :ui source).
:ok = Dala.Component.send_message(screen_pid, :chart, :refresh, %{value: 7})
:ok = Dala.Component.send_message(screen_pid, :chart, :refresh, %{value: 7},
         channel: {:chart, :commands}, correlation_id: "c-2")
```

`Dala.Component.send_message/4-5` resolves the active component through
`Dala.ComponentRegistry.lookup_by_id/2` and returns `{:error, :not_found}` for
unknown ids or `{:error, :dead_target}` after cleaning up stale registrations.
`Dala.Component.lookup(screen_pid, component_id)` exposes the same lookup.
`Dala.Component.emit/3-4` returns `{:error, :missing_component_context}` when
the socket lacks owner screen/component id context. Both APIs validate through
`Dala.Message.new/1` and use the default component channel
`{:component, component_id}`; component `handle_message/2` receives the
unwrapped `%Dala.Message{}` and `handle_info/2` is not called when it is
exported. See also [components.md](components.md) for component identity and
duplicate-id behavior.

### Request/reply

`Dala.Message.send/3-4` builds and dispatches a `:dispatch` message with the
same options as `Dala.Screen.send_message/3-4` (channel default
`{:dispatch, :direct}`). `Dala.Message.reply/3-4` validates the original
message, requires `meta.reply_to`, preserves `meta.correlation_id`, merges
options metadata, and dispatches to the reply-to target (including
`{:screen, identifier}`):

```elixir
# Request: options include reply_to and correlation_id.
:ok = Dala.Message.send(worker, :ping, %{n: 1}, reply_to: self(), correlation_id: "c-1")

# Worker receives {:dala_message, message} and replies.
:ok = Dala.Message.reply(message, :pong, %{ok: true})
# => {:dala_message, %Dala.Message{event: :pong, meta: %{correlation_id: "c-1"}}}
```

A message without `meta.reply_to` returns `{:error, :missing_reply_to}` and
delivers nothing.

### Screen targets in the message API

`Dala.Message.dispatch/2` and `emit/2` also accept `{:screen, identifier}`
where `identifier` is a screen pid, id, or name resolved through
`Dala.Screen.Manager.resolve/1`:

```elixir
:ok = Dala.Message.dispatch({:screen, :home}, message)
:ok = Dala.Message.emit({:screen, 0}, message)   # logs/drops failures
```

Missing screens return `{:error, :not_found}`; stale registered pids return
`{:error, :dead_target}` and are cleaned up. `emit/2` logs and returns `:ok`
without delivering. Each successfully delivered send, reply, or screen target
dispatch emits at most one `Dala.Message.Trace` entry; validation and target
failures emit none.

### Non-UI targets (UI → non-UI)

Use `Dala.Message.dispatch/2` to send a contract message to a pid, registered
process name, or `{:via, mod, key}` tuple:

```elixir
:ok = Dala.Message.dispatch(MyApp.WorkerPid, message)
:ok = Dala.Message.dispatch(MyApp.Worker, message)
:ok = Dala.Message.dispatch({:via, Registry, {MyApp.Registry, :worker}}, message)
# Screen target form (resolved through Dala.Screen.Manager):
:ok = Dala.Message.dispatch({:screen, :home}, message)
```

`dispatch/2` returns `:ok | {:error, reason}` and logs/drops invalid messages
or unresolvable targets without crashing the sender. `Dala.Message.emit/2` is
the fire-and-forget variant that always returns `:ok` and logs failures (like
`Dala.Event.emit/5`). Messages may be `%Dala.Message{}` structs, envelope
tuples, or attribute lists/maps accepted by `Dala.Message.new/1`.

See [`screen_manager_pubsub.md`](screen_manager_pubsub.md) for screen lifecycle
and PubSub interactions.

## Tracing and developer inspection

`Dala.Message.Trace` provides opt-in tracing for contract traffic. Tracing is
off by default; its ETS table is created lazily and `broadcast/1` is a single
`ets.whereis` check when disabled (no trace messages or subscriber buffers).

```elixir
# In IEx connected to the running app:
Dala.Message.Trace.start()
Dala.Message.Trace.subscribe()

# Filter with a function:
Dala.Message.Trace.subscribe(fn msg -> msg.channel == {:platform, :camera} end)

# Or with match fields:
Dala.Message.Trace.subscribe(channel: {:device, :lifecycle}, kind: :device)

# Unsubscribe / stop:
Dala.Message.Trace.unsubscribe()
Dala.Message.Trace.stop()
```

Tracers receive `{:dala_message_trace, %Dala.Message{}}` for messages
published via PubSub, dispatched via `Dala.Message`/screen manager, or
classified at the native/device ingress boundary. Each trace includes `kind`,
`source`, `channel`, `event`, and `payload`.

For bounded debugging sessions use the collector helpers (same shape as
`Dala.Event.Trace`):

```elixir
collector = Dala.Message.Trace.capture(limit: 50)
# ... reproduce the issue ...
messages = Dala.Message.Trace.drain(collector)
Dala.Message.Trace.stop_capture(collector)
```

`Dala.Event.Trace` remains event-shaped (`{:dala_trace, addr, event, payload}`)
and unchanged; use `Dala.Message.from_event/1` to bridge UI events into the
message contract when needed.

## Internal framework messages

Framework-internal messages between screens, components, and dev tooling have
documented shapes in `Dala.Message.Internal`. They are handled by framework
clauses before user `handle_info/2` callbacks and are not exposed as public
contract messages (use `Dala.Message.Internal.envelope/1` only for tracing or
adapters).

| Constructor | Shape | Purpose |
|---|---|---|
| `Internal.component_changed(id, module)` | `{:component_changed, id, module}` | Component state changed; screen re-renders |
| `Internal.back()` | `{:dala, :back}` | System back gesture request |
| `Internal.launch_notification(json)` | `{:dala_launch_notification, json}` | Raw launch notification payload |
| `Internal.file_result(event, sub, json)` | `{:dala_file_result, event, sub, json}` | Raw file/camera/photo/scan result wrapper |
| `Internal.hot_reload()` | `:__dala_hot_reload__` | Hot-reload cast trigger |
| `Internal.screen_lifecycle(event, payload)` | `{:dala_screen_lifecycle, event, payload}` | Screen lifecycle signal |

`Internal.envelope/1` adapts each documented shape to a
`%Dala.Message{kind: :internal}` envelope for tracing/adapters and returns
`:passthrough` for unknown terms. Unknown string event names use existing
atoms only (`:unknown` fallback) and never create atoms.

Behavioral notes:

- `{:component_changed, id, module}` triggers a screen re-render so native
  component props are refreshed; tests pin both the shape and re-render path.
- Launch notification and file-result wrappers are raw internal transport
  shapes: screens decode them to user-facing messages (`{:notification, map}`,
  `{:camera, :photo, map}`, etc., or their canonical envelopes in envelope
  delivery mode) and never expose the raw wrapper as a contract message.
- Back navigation, hot reload, and component-change messages do not invoke
  user `handle_info/2` clauses under either delivery mode.

## Related guides

- [event_model.md](event_model.md)
- [screen_manager_pubsub.md](screen_manager_pubsub.md)
- [plugin_architecture.md](plugin_architecture.md)

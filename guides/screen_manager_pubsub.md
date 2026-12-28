# Screen Manager & PubSub

Use this guide when you need inter-screen communication or screen lookup/dispatch by name/id/pid.

**Related guides:** [navigation.md](navigation.md), [events.md](events.md), [screen_lifecycle.md](screen_lifecycle.md).

Dala provides two powerful features for inter-screen communication and screen lifecycle management:

1. **Screen Manager** - Auto-registers screens with unique IDs, allows querying by name/id/pid
2. **PubSub** - Lightweight publish-subscribe for broadcasting messages between screens

## Screen Manager

The `Dala.Screen.Manager` tracks all active screens in your application. Screens auto-register when started and unregister when they terminate.

### Features

- **Auto-registration**: Screens register themselves automatically on start
- **Unique IDs**: Each screen gets a sequential integer ID
- **Multiple lookup methods**: Find screens by ID, name, or PID
- **List all screens**: Get a snapshot of all active screens

### API

#### `Dala.Screen.Manager`

```elixir
# Register a screen (called automatically by Dala.Screen)
Dala.Screen.Manager.register(id, name, pid, module)

# Unregister a screen (called automatically on terminate)
Dala.Screen.Manager.unregister(pid)

# Generate a unique screen ID
Dala.Screen.Manager.next_id()

# List all registered screens
Dala.Screen.Manager.list()
# => [%{id: 0, name: :home, pid: #PID<0.123.0>, module: MyApp.HomeScreen}]

# Send a raw message to a screen by identifier (legacy behavior)
Dala.Screen.Manager.dispatch(:home, {:update, data})
Dala.Screen.Manager.dispatch(0, {:update, data})
Dala.Screen.Manager.dispatch(pid, {:update, data})

# Send a contract message (validated, delivered as {:dala_message, message})
{:ok, message} =
  Dala.Message.new(
    kind: :dispatch,
    source: [kind: :service, id: MyApp.Worker],
    channel: {:worker, :sync},
    event: :completed
  )

Dala.Screen.Manager.dispatch(:home, message)
# Unknown names/ids/pids -> {:error, :not_found}
# Registered but dead pid -> {:error, :dead_target}
```

For non-UI targets from a screen or service, use
`Dala.Message.dispatch/2` with a pid, registered name, or
`{:via, mod, key}`; `Dala.Message.emit/2` is the fire-and-forget log-and-drop
variant. See [`message_bus.md`](message_bus.md) for the full contract.

#### `Dala.Screen`

```elixir
# Send a message to any screen
Dala.Screen.Screen.dispatch(:home, {:update, data})
Dala.Screen.Screen.dispatch(0, {:update, data})
Dala.Screen.Screen.dispatch(pid, {:update, data})

# List all screens
Dala.Screen.list()
# => [%{id: 0, name: :home, pid: #PID<0.123.0>, module: MyApp.HomeScreen}]
```

### Usage Example

```elixir
defmodule MyApp.HomeScreen do
  use Dala.Spark.Dsl

  dala do
    screen name: :home do
      column do
        text "Home Screen"
      end
    end
  end

  def handle_info({:update, data}, socket) do
    # Handle messages from other screens
    {:noreply, Dala.Socket.assign(socket, :data, data)}
  end
end

# From another module or screen
defmodule MyApp.OtherScreen do
  use Dala.Spark.Dsl

  dala do
    screen name: :other do
      column do
        text "Other Screen"
        button "Send Update", on_tap: :send_update
      end
    end
  end

  def handle_event(:send_update, _params, socket) do
    # Send message to home screen by name
    Dala.Screen.Screen.dispatch(:home, {:update, %{value: 42}})
    {:noreply, socket}
  end
end
```

## PubSub

`Dala.PubSub` provides a lightweight publish-subscribe system using Elixir's built-in `Registry`. No Redis, no adapters — just fast local pubsub.

### Features

- **Simple API**: Subscribe, unsubscribe, broadcast, contract publish
- **Typed topics**: Legacy binary topics or `{namespace, key}` tuples
- **Contract delivery**: Opt-in canonical `%Dala.Message{}` envelopes
- **Local-only**: Fast in-process communication
- **No dependencies**: Uses Elixir's Registry
- **Broadcast exclusion**: `broadcast_from/4` and `publish(..., from: pid)` exclude the sender

### API

```elixir
# Start a pubsub instance (in your supervision tree)
{Dala.PubSub, name: MyApp.PubSub}

# Subscribe to a topic with legacy raw delivery (default)
Dala.PubSub.subscribe(MyApp.PubSub, "user:123")

# Subscribe for canonical %Dala.Message{} envelopes on a typed topic
Dala.PubSub.subscribe(MyApp.PubSub, {:user, 123}, delivery: :envelope)

# Unsubscribe from a topic
Dala.PubSub.unsubscribe(MyApp.PubSub, "user:123")

# Broadcast a raw term to raw subscribers (legacy path)
Dala.PubSub.broadcast(MyApp.PubSub, "user:123", {:message, data})

# Broadcast excluding the sender (raw subscribers)
Dala.PubSub.broadcast_from(MyApp.PubSub, self(), "user:123", {:message, data})

# Publish a canonical envelope to envelope subscribers
{:ok, message} =
  Dala.PubSub.publish(MyApp.PubSub, {:user, 123}, :updated, %{id: 123})

# Publish excluding the sender
Dala.PubSub.publish(MyApp.PubSub, {:user, 123}, :updated, %{id: 123}, from: self())

# Get subscriber count (counts all live subscribers on the topic)
Dala.PubSub.subscriber_count(MyApp.PubSub, "user:123")
```

### Raw compatibility and migration

Existing code keeps working unchanged:

- `subscribe/2` registers raw delivery; `broadcast/3` and `broadcast_from/4` deliver
  the exact raw term to raw subscribers only.
- `publish/4-5` builds a `%Dala.Message{kind: :pubsub}` and delivers
  `{:dala_message, message}` to `:envelope` subscribers only.
- Raw and envelope subscribers can share a topic without crossing shapes.
- Invalid topics, delivery modes, and events return `{:error, reason}` and do
  not register or deliver.

Migrate incrementally: add envelope subscribers with `delivery: :envelope`,
publish typed contract messages, then move handlers from raw tuple matching to
`{:dala_message, %Dala.Message{}}` matching. See
[`message_bus.md`](message_bus.md) for the envelope contract.

### Usage Example

```elixir
defmodule MyApp do
  use Application

  def start(_type, _args) do
    children = [
      {Dala.PubSub, name: MyApp.PubSub}
    ]

    Supervisor.start_link(children, strategy: :one_for_one)
  end
end
```

```elixir
defmodule MyApp.ChatScreen do
  use Dala.Spark.Dsl

  dala do
    attribute :messages, :list, default: []

    screen name: :chat do
      column do
        text "Chat Room"
        button "Send", on_tap: :send_message
      end
    end
  end

  def mount(_params, _session, socket) do
    # Subscribe to chat room on mount
    Dala.PubSub.subscribe(MyApp.PubSub, "chat:room:123")
    {:ok, socket}
  end

  def handle_info({:message, text}, socket) do
    # Handle incoming messages
    messages = socket.assigns.messages ++ [text]
    {:noreply, Dala.Socket.assign(socket, :messages, messages)}
  end

  def handle_event(:send_message, _params, socket) do
    # Broadcast message to all subscribers
    Dala.PubSub.broadcast(MyApp.PubSub, "chat:room:123", {:message, "Hello"})
    {:noreply, socket}
  end
end
```

### Spark DSL Integration

You can also declare PubSub subscriptions declaratively in your screens.
Subscriptions attach on mount and detach on terminate, and are scoped to the
declared topics (unrelated messages are not forwarded to the handler).

```elixir
defmodule MyApp.ChatScreen do
  use Dala.Spark.Dsl

  dala do
    attribute :messages, :list, default: []

    pubsub do
      subscribe "chat:room:123",
        on_message: :handle_chat,
        pubsub: MyApp.PubSub
    end

    screen name: :chat do
      column do
        text "Messages: @messages"
      end
    end
  end

  def handle_chat({:message, text}, socket) do
    messages = socket.assigns.messages ++ [text]
    {:noreply, Dala.Socket.assign(socket, :messages, messages)}
  end
end
```

Options:

- `pubsub:` — PubSub instance name (defaults to `Dala.PubSub`)
- `delivery:` — `:raw` (default; handler receives the original raw message
  shape from `broadcast/3`) or `:envelope` (handler receives
  `%Dala.Message{}` from `publish/4-5`)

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

Legacy DSL subscriptions without `pubsub:`/`delivery:` keep the documented raw
handler shape. Previously the transformer forwarded every `handle_info`
message to the handler; now only messages delivered for declared topics reach
it (pass through other messages with your own `handle_info/2` if needed).

## Comparison with Phoenix.PubSub

| Feature | Phoenix.PubSub | Dala.PubSub |
|---------|---------------|-------------|
| Adapters | PG2, Redis | None (Registry only) |
| Distribution | Yes (multi-node) | No (local only) |
| Dependencies | phoenix_pubsub | None |
| API | Full-featured | Minimal |
| Use case | Multi-server apps | Single-device apps |

Dala.PubSub is designed for single-device applications where you need fast, simple pubsub without the overhead of distributed systems. For multi-node scenarios, use Phoenix.PubSub with the PG2 or Redis adapter.


## Related guides

- [navigation.md](navigation.md)
- [events.md](events.md)
- [message_bus.md](message_bus.md)

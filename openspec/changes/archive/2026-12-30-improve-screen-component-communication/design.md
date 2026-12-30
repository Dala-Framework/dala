# Design

## Context

See `proposal.md` for motivation and the two spec deltas for required behavior. Current implementation facts that constrain the design:

- `Dala.Screen` is a facade over `Dala.Screen.Screen`; it exposes `dispatch/3` for UI events but not `Dala.Screen.Screen.dispatch/2` (the screen-manager dispatch), so callers reach into `Dala.Screen.Manager` directly.
- `Dala.Screen.Manager` owns an ETS screen registry (`{id, name, pid, module}`), resolves by pid/id/name, wraps `%Dala.Message{}` / `{:dala_message, _}` with validation, sends raw terms unchanged, and emits `Dala.Message.Trace` entries only for contract envelopes that were actually sent.
- `Dala.Message.deliver/2` resolves pid/atom/`{:via, _, _}` through `Dala.Event.Target.resolve/2`, validates/wraps, sends, and traces once. `meta` is an arbitrary map validated only as a map; `reply_to`/`correlation_id` are conventional keys.
- `Dala.Screen.Screen` handles canonical `{:dala_message, %Dala.Message{}}` envelopes by falling through `inbound_payload/2` to user `handle_info/2`. `message_delivery: :envelope` classifies native/device messages into `{:dala_message, msg}`; legacy mode keeps legacy tuples.
- `Dala.Ui.NativeView.Server` hosts each component as an unlinked GenServer with its own `Dala.Socket`, forwards native string events to `handle_event/3`, decodes JSON payloads safely, scans component events via ingress, and sends `{:component_changed, id, module}` to its owner screen after callbacks. The component socket currently carries no owner screen or component id.
- `Dala.Ui.NativeView.Registry` keys components by `{screen_pid, id, module}` (plus reverse pid key); duplicate ids are only rejected for the same module. `Dala.Event.Target.resolve({:component, id}, scope)` only searches `scope.component_chain`, which the screen render path always passes as `[]`; active native-view components are reachable only through the component registry.
- Native event registrations store `target_pid` resolved at render time in `Dala.Ui.EventRegistry`; `Dala.Screen.Screen` forwards an event to a target pid other than itself via `Dala.Event.dispatch/4`.

Constraints: Elixir-only change; no edits to `priv/protocol`, NIF Rust code, or Swift/Kotlin/ObjC. Existing tests and legacy handler shapes must continue passing; `mix format` and `mix credo --strict` stay clean.

## Goals / Non-Goals

**Goals:**
- One ergonomic send path for screen↔screen and non-UI↔screen using `%Dala.Message{}` with predictable errors and single tracing.
- Request/reply and correlation helpers usable by screens, components, and plain processes.
- Optional `handle_message/2` canonical message callback for screens and components with clear precedence over `handle_info/2`.
- Bidirectional screen↔component messaging and canonical component-targeted UI events, with component id lookup and context.
- Fully backward compatible defaults.

**Non-Goals:**
- Replacing `Dala.Event` or changing the native event wire/protocol.
- Implementing the full render-tree runtime for `Dala.Event.Component` (stateful widget-owning components); this change integrates with the existing `Dala.Ui.NativeView` component runtime.
- Distributed messaging, cross-node guarantees, delivery acknowledgements, retries, or ordering beyond local BEAM mailboxes.
- A new broadcast API or auto-starting PubSub; multi-subscriber fan-out remains `Dala.PubSub` / `Dala.Screen.broadcast` can be considered later.
- Changing legacy `handle_info/2` tuple shapes or mandatory migration of existing screens/components.

## Decisions

### 1. Screen facade: expose dispatch and add `send_message/3-4`

- Add `Dala.Screen.dispatch(identifier, message)` delegating to `Dala.Screen.Screen.dispatch/2` -> `Dala.Screen.Manager.dispatch/2`. This preserves existing raw-term behavior and contract validation/errors.
- Add `Dala.Screen.send_message(identifier, event, payload \\ nil, opts \\ [])` returning `:ok | {:error, reason}`:
  - Builds a `%Dala.Message{kind: :dispatch}` via `Dala.Message.new/1`, then calls `Dala.Screen.Manager.dispatch(identifier, message)` (one trace point; no double trace).
  - Defaults: `channel: opts[:channel] || {:screen, :dispatch}`; `source: opts[:source] || default_source()`; `meta`: `opts[:meta]` map (default `%{}`) merged with `reply_to:` / `correlation_id:` options when provided (explicit options win).
  - Validation errors from `Message.new/1` return directly before any lookup/send; lookup/send returns Manager errors (`:not_found`, `:dead_target`).
  - `default_source/0` (shared helper on `Dala.Message`): if `self()` is a registered screen, `%Dala.Message.Source{kind: :ui, id: screen.name || screen.module, pid: self()}`; otherwise if the process has a registered name, `%Source{kind: :service, id: name, pid: self()}`; else `%Source{kind: :service, id: :process, pid: self()}`. Overridable via `source:`/`source_id:`.
- Also add `Dala.Message.send(target, event, payload \\ nil, opts \\ [])` using the same builder/defaults/channel (`{:dispatch, :direct}`) for pid/atom/via/screen targets, delegating to `Message.dispatch/2` so validation, resolution, and tracing stay centralized.
- Alternatives rejected: making `screen` a separate message module (duplicates validation/trace); returning `{:ok, message}` (breaks the consistent `:ok | {:error, reason}` dispatch contract; callers needing the struct can use `Message.new/1` + `dispatch/2`).

### 2. Screen manager resolves targets; `Message` gains `{:screen, identifier}` targets

- Extract public `Dala.Screen.Manager.resolve(identifier) :: {:ok, pid} | {:error, :not_found | :dead_target}` from the existing private `lookup_pid/1` and use it in `Manager.dispatch/2` (same behavior as today, including stale ETS cleanup).
- Add `Dala.Screen.Manager.info(pid)` (or equivalent lookup by pid) returning the screen map `%{id, name, pid, module}` for `default_source/0` and sender diagnostics.
- In `Dala.Message.deliver/2`, match `{:screen, identifier}` before generic `Dala.Event.Target.resolve/2` and resolve via `Manager.resolve/1`. `Dala.Message.dispatch/2` and `emit/2` thus accept this form; `emit` keeps log-and-drop and `:ok` on failure. Other targets keep `Dala.Event.Target.resolve/2` behavior.
- Alternatives rejected: extending `Dala.Event.Target` with screen registry coupling (Target is render/event-scoped and should stay independent of the screen manager); requiring non-UI callers to know `Dala.Screen.Manager.dispatch` (two APIs for one job).

### 3. Reply and correlation

- Add `Dala.Message.reply(message_or_envelope, event, payload \\ nil, opts \\ [])` returning `:ok | {:error, reason}`:
  - Unwrap/validate the original with existing `Message.unwrap/1`; extract `meta.reply_to`. Missing/nil reply-to returns `{:error, :missing_reply_to}`.
  - Build a new `%Dala.Message{kind: :dispatch}` via `Message.new/1` with target = `reply_to`, `channel: opts[:channel] || original.channel`, `source: opts[:source] || default_source()`, and `meta` containing the original's `:correlation_id` when present (preserved unchanged), `opts[:meta]` merged, and `reply_to:` / `correlation_id:` options applied. The reply is dispatched through `Message.dispatch/2`, so `{:screen, identifier}`, pid, atom, and via reply-to targets all work and tracing happens once.
  - No implicit creation of a correlation id when the request had none (avoid pretending correlation exists); callers can pass `correlation_id:` explicitly.
- `send_message/4`, `Message.send/4`, and `reply/4` share a small private meta-building helper so `reply_to:`/`correlation_id:` are uniform; `meta` must still be a map or validation returns an error.
- Alternatives rejected: putting reply on `Dala.Screen` only (non-UI processes and components need it); auto-generating correlation ids in `Message.new/1` (would change existing message equality/tests).

### 4. Optional `handle_message/2` callback on screens

- Declare `@callback handle_message(Dala.Message.t(), Dala.Socket.t()) :: {:noreply, Dala.Socket.t()} | {:reply, term(), Dala.Socket.t()}` as an optional callback on `Dala.Screen` (and on `Dala.Ui.NativeView`). Do not generate a default implementation in `__using__`, so `function_exported?(module, :handle_message, 2)` reliably detects opt-in and legacy modules are unaffected.
- In `Dala.Screen.Screen`:
  - Add an explicit `handle_info` clause for `{:dala_message, %Dala.Message{} = msg}` before the generic clause. If the screen exports `handle_message/2`, call it with the unwrapped struct; otherwise keep the existing `handle_info` path (envelope reaches user `handle_info/2`).
  - In the generic fallback, after `inbound_payload/2`: if the result is `{:dala_message, %Dala.Message{} = msg}` and the screen exports `handle_message/2`, call `module.handle_message(msg, socket)`; otherwise call `module.handle_info(payload, socket)` as today. This covers direct dispatch, replies, contract PubSub, and `message_delivery: :envelope` normalized ingress. Legacy-mode native/device ingress still yields a legacy tuple -> `handle_info/2` only.
  - Route both callback results through the existing `handle_info_result/5` so navigation actions, renders, and changed-assignment tracking are identical.
- Precedence invariant: canonical envelope -> `handle_message/2` only when implemented; never also `handle_info/2`. No `handle_message/2` -> current behavior unchanged exactly.
- Alternatives rejected: always implementing a default `handle_message/2` that calls `handle_info` (hides opt-in and makes override detection impossible); changing `message_delivery` (orthogonal; legacy message shape compatibility must stay).

### 5. Component context, screen↔component messaging

- Extend `Dala.Socket` `__dala__` defaults with `screen_pid: nil`, `component_id: nil` (initialized in the struct and in `new/2` for pattern-match safety), and add `Dala.Socket.screen_pid/1` and `Dala.Socket.component_id/1`. In `Dala.Ui.NativeView.Server.init/1`, create the socket with `screen_pid` and `component_id` (and set component module identity if useful) before `mount/2` so component code has context from the first callback. Screens can leave them nil/self as appropriate.
- Add public functions on `Dala.Component` (facade over NativeView):
  - `emit(socket, event, payload \\ nil, opts \\ []) :: :ok | {:error, reason}`: requires socket context (`screen_pid`, `component_id`); default target is `socket.__dala__.screen_pid`, overridable by `opts[:target]` (any Message target form incl. `{:screen, identifier}`). Builds `%Dala.Message{kind: :dispatch}` with default source `%Source{kind: :ui, id: component_id, pid: self()}`, channel `opts[:channel] || {:component, component_id}`, meta options as above; dispatches via `Message.dispatch/2` and traces once. Missing context returns `{:error, :missing_component_context}`.
  - `send_message(screen_pid, component_id, event, payload \\ nil, opts \\ []) :: :ok | {:error, reason}`: resolves via `ComponentRegistry.lookup_by_id(screen_pid, component_id)` -> pid; missing -> `{:error, :not_found}`, dead -> cleanup + `{:error, :dead_target}`; builds a `:dispatch` message with channel `{:component, component_id}` and default source (caller's screen/service identity), dispatches via `Message.dispatch/2`.
  - `lookup(screen_pid, component_id)` (or `ComponentRegistry.lookup_by_id/2`) public for callers needing the pid.
- Component id uniqueness: change `NativeView.Registry.register/4` to reject any existing entry for `{screen_pid, id}` regardless of module (scan match_object; duplicate raises `ArgumentError` mentioning the id/screen/modules), and add `lookup_by_id/2` plus safe lookup when ETS table is absent (`:not_found` not badarg). `reconcile/2` keeps comparing `{id, module}` active keys. Existing plugin component keys are included by the same screen+id rule.
- Component `handle_message/2`: in `NativeView.Server`, add callback (optional, undeclared default) and route canonical `{:dala_message, %Message{}}` inbound payloads (direct or envelope-mode classified) to `module.handle_message(msg, socket)` when exported; otherwise keep existing `handle_info/2` delivery. Both paths update socket and send `{:component_changed, id, module}` to the owner screen as today. Add `handle_message/2` to `@optional_callbacks` on `Dala.Ui.NativeView`.
- Alternatives rejected: requiring components to send via `Dala.Message.dispatch(screen_pid, ...)` manually (no context, string-based source/channel everywhere); storing context in process dictionary (not visible in sockets/handlers).

### 6. Canonical component-targeted UI events and `handle_event/4`

- Add optional callback `handle_event(address :: Dala.Event.Address.t(), event :: atom(), payload :: term(), socket :: Dala.Socket.t()) :: {:noreply, Dala.Socket.t()} | {:reply, term(), Dala.Socket.t()}` to `Dala.Ui.NativeView` (`@optional_callbacks`). Existing `handle_event/3` (native string events) remains and is unchanged.
- `Dala.Event.Target.resolve({:component, id}, scope)`: keep ancestor-chain lookup first; if not found and `scope[:screen_pid]` is a live pid, resolve through `Dala.ComponentRegistry.lookup_by_id(screen_pid, id)`. Success returns `{:ok, component_pid}`; missing returns `{:error, {:component_not_found, id}}` (preserve existing error shape for missing ancestor tests where no screen lookup applies; tests cover both). This makes the existing `EventRegistry` target registration flow work unchanged: `target_pid` is resolved at render time and stored in the registry.
- In `Dala.Screen.Screen` native-event forwarding, if `target_pid != self()`, dispatch as today; dead/unmounted target pids are safe no-ops for `send/2` (optionally log debug when not alive).
- In `Dala.Ui.NativeView.Server`, add an explicit `handle_info` clause before the generic clause for `{:dala_event, %Dala.Event.Address{} = address, event, payload}`:
  - If the module exports `handle_event/4`, call it; accept `{:noreply, socket}` / `{:reply, _, socket}`; update state and send `{:component_changed, id, module}` to the screen.
  - Else pass the envelope to the module's `handle_info/2` (same behavior as generic handling; no crash for components that have not adopted the callback).
- Component-targeted widget events use the same render-generation-scoped `reg_id` registry as screen events; old registrations are dropped by `EventRegistry` resolution, and unmounted components are dead pids.
- Alternatives rejected: translating canonical events into string component events (loses address/generation/payload typing); only supporting ancestor chains (impossible in current screen render scope; documented `{:component, id}` would remain dead code).

### 7. Tracing and error semantics stay centralized

- All new send paths build with `Dala.Message.new/1` then call either `Dala.Screen.Manager.dispatch/2` (screen send) or `Dala.Message.dispatch/2` (send/reply/component). Those choke points validate/wrap, resolve targets, send once, and call `Dala.Message.Trace.broadcast/1` once only after a successful send. Failed validation/resolution emits no trace.
- Deterministic error vocabulary reuses existing ones (`:not_found`, `:dead_target`, validation tuples, `:missing_reply_to`, `:missing_component_context`, `:invalid_message`); component sends add `:not_found`/`:dead_target` with registry cleanup.
- No changes to `Dala.Event.Trace` or `Dala.Event.dispatch/4`.

## Risks / Trade-offs

- [Canonical envelope delivered to both callbacks] -> Explicit precedence: `function_exported?(module, :handle_message, 2)` sends canonical envelopes only to `handle_message/2`; no default implementation is generated; tests assert `handle_info/2` is not called. Legacy-mode ingress still returns legacy tuples, so existing shapes are untouched.
- [Existing envelope-mode screens rely on `handle_info/2`] -> They do not define `handle_message/2`, so behavior is identical; regression tests cover both message modes with and without the callback.
- [Component id uniqueness breaks an app that reuses an id across modules] -> Docs already state ids must be unique per screen; duplicate now raises early with a clear error. Mitigate in migration notes.
- [`{:component, id}` lookup overhead / missing registry] -> Lookup is an ETS match only on render/event-target resolution; `lookup_by_id` guards missing ETS table and returns `:not_found`. Existing ancestor-chain behavior is checked first.
- [Stale component pid after unmount] -> Event registry resolves targets at render time; component reconcile stops unmounted pids; send to dead pid is a safe no-op; registry cleans dead entries on lookup. Tests cover unmounted/missing targets.
- [Tracing duplicates] -> All paths funnel through Manager/Message dispatch; component/screen builders never trace directly. Add tests with a single tracer subscriber asserting one trace per delivered message and zero for failures.
- [Callback detection with unloaded/plugin modules] -> Use `is_atom(module)` + `function_exported?` only for atom modules; plugin tuple components skip callbacks and keep existing behavior; tests cover plugin components.
- [Default source identity requires screen registry] -> If a screen is not registered (tests/no manager), fallback to service/process source; callers can always override source. Tests cover both.

## Migration Plan

1. Add message helper APIs (`Dala.Message.send/4`, `reply/4`, `{:screen, identifier}` target resolution, shared default source/meta builder) and Manager `resolve/2`/info helpers; keep existing paths unchanged and add compatibility tests.
2. Expose `Dala.Screen.dispatch/2`, add `Dala.Screen.send_message/3-4`, and add screen `handle_message/2` optional callback + routing precedence; tests for legacy/envelope/direct/ingress paths and tracing.
3. Add component socket context, registry uniqueness/lookup_by_id, `Dala.Component` emit/send_message, and component `handle_message/2`; tests for bidirectional flows, invalid/dead targets, and re-render notifications.
4. Add component `handle_event/4`, `Target` registry fallback, and NativeView server canonical event clause; tests for widget `target: {:component, id}`, fallback handle_info, unmounted/missing targets, native handle_event/3 unchanged.
5. Update guides (`message_bus.md`, `screen_manager_pubsub.md`, `event_model.md`, `events.md`) and relevant module docs; run `mix format`, `mix credo --strict`, targeted and full test suites; verify no native/protocol files changed.

Rollback: all changes are additive Elixir modules/functions/callbacks plus component id uniqueness; revert the commits to restore prior behavior. No wire/persisted-data migration. No new dependencies or supervision children (component registry already supervised in `Dala.App`).

## Open Questions

None blocking; exact helper names (`send_message/3-4`, `Message.send/4`) can be adjusted during implementation without changing spec behavior.

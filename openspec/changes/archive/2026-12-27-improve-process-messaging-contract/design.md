# Design

## Context

Current messaging paths in Dala are independent:

- UI events use `{:dala_event, %Dala.Event.Address{}, event, payload}` via `Dala.Event`; `Dala.Event.Bridge` converts legacy native tuples into that envelope.
- `Dala.Platform.PubSub` is a thin `Registry` (`keys: :duplicate`) with binary topics and raw terms; `Dala.PubSub` delegates to it. Spark's `pubsub` DSL section currently generates a stub transformer that forwards all `handle_info` messages to a handler.
- `Dala.Screen.Manager` stores screens in ETS (`{id, name, pid, module}`) and `dispatch/2` sends arbitrary terms by id/name/pid.
- Native/device results reach screens as ad-hoc tuples (`{:dala_device, ...}`, `{:camera, :photo, ...}`, `{:permission, ...}`, `{:webview, ...}`, etc.), with some JSON decoding and atom-safety handling in `Dala.Screen`.
- Framework-internal messages (`{:component_changed, id, module}`, `{:dala, :back}`, `{:dala_launch_notification, json}`, `{:dala_file_result, ...}`, hot-reload cast) are handled before user `handle_info/2` but undocumented and untested as a contract.
- Device fan-out (`Dala.Device.Device`, `Ios`, `Android`) and feature modules (`notify`, `settings`, `permissions`, `webview`, `alert`, etc.) each send their own tuple shapes.

See `proposal.md` for motivation and `specs/message-bus/spec.md` for required behavior. Constraints: additive/no native changes (`priv/protocol`, NIF, Swift/Kotlin untouched), existing tests and handler shapes must keep passing, `mix format` and `mix credo --strict` must stay clean, and existing Dev/Test tooling (`Dala.Test.send_message`, `Dala.Event.Trace`) must keep working.

## Goals / Non-Goals

**Goals:**
- One validated, versioned message envelope usable by UI and non-UI processes.
- Typed PubSub topics with opt-in contract delivery alongside unchanged legacy PubSub.
- Contract-aware screen target dispatch with clear errors and dead-target handling.
- Native/device ingress normalization visible to contract consumers and tracing while preserving legacy `handle_info/2` shapes by default.
- Documented/tested internal message shapes and lifecycle cleanup.

**Non-Goals:**
- Changing the binary render protocol, NIF declarations, or native/Swift/Kotlin/ObjC code.
- Replacing `Dala.Event.Address`/event routing or rewriting the legacy `Dala.Event.Bridge`.
- Distributed PubSub (Phoenix.PubSub/Redis) or cross-node delivery guarantees.
- Persistence, ordering guarantees beyond local BEAM message ordering, or delivery acknowledgements.
- Mandatory auto-start of a global PubSub instance inside `Dala.App` (apps continue to supervise their bus as today).

## Decisions

### 1. Envelope: `%Dala.Message{}` wrapped in `{:dala_message, %Dala.Message{}}`

Fields:

- `version :: 1` — contract version.
- `kind` — one of `:ui_event | :device | :platform | :pubsub | :dispatch | :internal` (finite atom vocabulary).
- `source` — `%Dala.Message.Source{kind: :ui | :service | :native | :device, id: term(), pid: pid() | nil}`. Validation requires kind in the finite vocabulary and a non-pid/ref/fun `id` (`pid` is captured separately for local reply diagnostics).
- `channel` — binary legacy topic or typed topic `{namespace :: atom(), key :: term()}`; id-like terms must pass the same exclusion rules as `Address.validate_id/1` (no pid/ref/fun).
- `event` — atom.
- `payload` — opaque term (not deeply validated on hot paths).
- `meta` — map of optional metadata (`correlation_id`, `reply_to`, `trace_id`, etc.); `reply_to` may hold a pid/via term.

On the mailbox the envelope is always `{:dala_message, %Dala.Message{}}`. The tag avoids collisions with arbitrary user messages and matches the existing `{:dala_event, ...}` convention. `new/1` returns `{:ok, msg} | {:error, reason}`, `new!/1` raises; validation never converts runtime strings to atoms. Helpers (`envelope?/1`, `match?/2`, `to_map/1`, `format/1`) live on `Dala.Message`.

Alternatives rejected:
- Extending `{:dala_event, addr, event, payload}` to all messages — couples non-UI traffic to widget addresses and cannot represent services/device channels cleanly.
- Bare struct/map — collides with user messages and lacks a cheap `envelope?/1` guard.
- Positional tuple without version — brittle to evolve.

### 2. UI event interop stays an adapter

`Dala.Message.from_event(envelope_or_addr_event, opts)` converts `{:dala_event, %Address{}, event, payload}` into `%Dala.Message{kind: :ui_event, ...}` preserving the address in payload/meta (e.g. `channel: {:ui, screen}` and payload `%{address: addr, value: payload}` or explicit address field in metadata); `to_event/1` reverses it losslessly. `Dala.Event.dispatch/4` remains unchanged; event tracing (`Dala.Event.Trace`) remains event-shaped. Publishing a UI event to a contract subscriber explicitly bridges it; no implicit double-delivery to screens.

### 3. Typed topics and opt-in PubSub delivery

- Topic validation accepts legacy binary topics as-is and typed topics `{namespace_atom, key}` where `key` passes the id exclusion rules. Malformed topics return `{:error, reason}`.
- `Dala.Platform.PubSub` stores a delivery mode in each Registry value: legacy `subscribe/2` keeps `:raw` (value compatible with existing `nil`/mode normalization); new `subscribe(pubsub, topic, opts)` with `delivery: :envelope` registers `:envelope`. Value normalization treats `nil` as `:raw` so legacy entries remain valid.
- Legacy `broadcast/3`/`broadcast_from/4` continue to deliver raw terms to `:raw` subscribers only (preserving sender exclusion). New `publish(pubsub, topic, event, payload \\ nil, opts \\ [])` builds a `%Dala.Message{kind: :pubsub, ...}` and delivers `{:dala_message, msg}` to `:envelope` subscribers, honoring `from`/sender exclusion. Mixed subscribers on the same topic therefore receive only their chosen shape.
- `subscriber_count/2` counts all live Registry entries (Registry auto-cleans on process death). `Dala.PubSub` facade delegates the added arities.
- Spark `pubsub` DSL wiring is aligned in the same change: generated subscriptions actually subscribe in `mount`/terminate using the declared topic (raw delivery by default so documented handler shapes keep working), with an optional delivery mode to opt into envelopes; handler clauses are scoped to declared subscriptions rather than forwarding every message. This is covered by DSL tests before changing the transformer.

Alternatives rejected: new `Dala.MessageBus` module per user choice of extending envelope/PubSub/dispatch; changing `broadcast/3` to wrap terms (breaks existing subscribers/tests).

### 4. Screen and process dispatch

- `Dala.Screen.Manager.dispatch/2`: raw terms keep sending unchanged. If the argument is `%Dala.Message{}` (or already `{:dala_message, _}`), it is validated and wrapped/delivered as `{:dala_message, msg}`. Target lookup keeps `{:error, :not_found}` for unknown names/ids; a pid that was registered but is no longer alive returns `{:error, :dead_target}` and cleans its ETS entry best-effort (lookup is point-in-time; BEAM send remains asynchronous).
- Screen → non-UI targets: `Dala.Message.dispatch(target, message_or_envelope)` resolves external target forms (`pid`, registered atom, `{:via, mod, key}`) via `Dala.Event.Target.resolve/2`, validates/wraps, sends to the resolved pid, and returns `:ok | {:error, reason}`. Callers choosing fire-and-forget log-and-drop semantics mirror `Dala.Event.emit`; no crashes on dead targets. Screen-targeted dispatch continues to use `Dala.Screen.Manager.dispatch/2` (and `Dala.Screen.Screen.dispatch/2` delegates).
- ETS registration/lifecycle stays owned by `Dala.Screen.Manager` monitors; no new registry process.

### 5. Native/device ingress normalization at a single boundary

Add an ingress classifier/adapter (`Dala.Message.Ingress`):

- Maps known native/device shapes to `{channel, event, payload}` with `source.kind: :native | :device`:
  - `{:dala_device, event}` / `{:dala_device, event, payload}` → channel `{:device, :lifecycle}` (or subsystem category), event, payload.
  - `{:dala_device_ios, ...}` / `{:dala_device_android, ...}` → source native, channel `{:device, :ios | :android}`.
  - Platform API results: `{:camera, ...}`, `{:photos, ...}`, `{:files, ...}`, `{:audio, ...}`, `{:storage, ...}`, `{:scan, ...}` → channel `{:platform, subsystem}`, event = sub-event (`:photo`, `:picked`, `:cancelled`, …), payload.
  - `{:permission, name, result}`, `{:location, ...}`, `{:motion, ...}`, `{:biometric, ...}`, `{:nfc, ...}`, `{:webview, ...}`, `{:alert, ...}`, `{:notification, ...}`, `{:push_token, ...}`, `{:settings, ...}`, `{:linking, ...}`, `{:bluetooth, ...}`, `{:wifi, ...}`, `{:clipboard, ...}` → channel `{:platform, subsystem}`, event, payload.
  - `{:dala_file_result, event, sub, json}` and `{:dala_launch_notification, json}` are decoded with existing safe atom handling first, then classified.
- Unknown shapes return `:passthrough` (delivered unchanged). Decoding uses `String.to_existing_atom/1` rescue/fallback (current `to_atom_safe/1`) so malformed/unknown strings never allocate atoms.
- Normalization runs on the Elixir ingress path: `Dala.Screen` inbound routing, `Dala.Ui.NativeView.Server` inbound messages, and device fan-out (`Dala.Device.Device/Ios/Android`, which gains an opt-in envelope delivery mode alongside legacy tuples). Feature modules (`webview`, `alert`, `notify`, `permissions`, `settings`, `linking`, etc.) keep sending their existing tuples; the ingress handles them, avoiding producer churn and preserving direct-send behavior.

Delivery compatibility:

- Screens/components declare their delivery mode at use time: `use Dala.Screen, message_delivery: :envelope` (default `:legacy`) exposed via a generated function consulted by the screen server. Default `handle_info/2` receives the legacy tuple exactly as today (including existing framework clauses); opted-in handlers receive only `{:dala_message, %Dala.Message{}}`. The framework chooses exactly one shape per delivery, preventing double delivery.
- Contract-aware consumers (PubSub envelope subscribers, device envelope subscribers, message trace) observe the normalized envelope via the same classifier; UI event envelopes still convert via `from_event/1` only when explicitly published.

Alternatives rejected: rewriting every producer/native emitter (NIF changes out of scope, larger regression surface); delivering both shapes by default (ambiguous handlers/double side effects).

### 6. Internal framework messages documented and adapted, not exposed

Define `Dala.Message.Internal` specs/constructors for framework message shapes (`{:component_changed, id, module}`, `{:dala, :back}`, `{:dala_launch_notification, json}`, `{:dala_file_result, event, sub, json}`, hot-reload cast, and lifecycle signals). Framework clauses stay before user `handle_info/2`, so internal traffic is never surfaced as user contract messages. Tests pin the documented shapes and adapters; envelope conversion is available for tracing/adapters only.

### 7. Tracing is opt-in and cheap when off

Add `Dala.Message.Trace` backed by an ETS table created lazily on `start/subscribe` (mirroring `Dala.Event.Trace`). Message publish/dispatch/ingress checks `:ets.whereis(table)` once and does nothing when absent, so tracing disabled allocates no trace messages. When enabled, tracers receive `{:dala_message_trace, %Dala.Message{}}` with filters supported. `Dala.Event.Trace` stays event-shaped; UI event-to-message bridging may also emit message trace when explicitly published. Dev inspection helpers can subscribe/drain through this module.

## Risks / Trade-offs

- [Double delivery or changed handler shapes] → Legacy delivery is default; opt-in mode is per screen/component; ingress chooses exactly one shape; compatibility tests cover raw PubSub, raw dispatch, device tuples, UI events, and mixed screens.
- [Ingress misclassifies user tuples] → Classifier only runs on framework/delivered shapes in ingress and known subsystem tags; unknown terms pass through unchanged; table-driven tests cover every documented shape and unknown/malformed inputs.
- [Atom exhaustion from native JSON] → Existing safe existing-atom decoding only; new validation never calls `String.to_atom/1`; tests include unknown JSON string keys.
- [Hot-path overhead for high-frequency events] → UI event path and native fast paths remain legacy tuples unless opt-in/traced; envelope creation only at contract boundary or when message tracing/contract subscribers exist; trace check is one ETS lookup.
- [Registry delivery filtering changes legacy behavior] → Legacy `subscribe/2` normalizes to `:raw`; `broadcast/3` targets `:raw` only; existing PubSub tests act as regression guard; mixed-mode tests added.
- [Dead-target races] → Lookup errors are deterministic at call time; BEAM send remains async and best-effort, documented as such.
- [Spark DSL pubsub transformer previously forwarded all messages] → Fix wiring behind tests and keep documented handler shape default; opt-in envelope option; document migration.
- [API surface sprawl] → Centralize helpers in `Dala.Message`/`Dala.Message.Ingress`/`Dala.Message.Trace`; keep existing modules as thin facades; avoid adding new dependencies.

## Migration Plan

1. Add `Dala.Message` / `Source` / validation helpers and envelope/event interop with tests (no behavior change to existing paths).
2. Extend PubSub with contract topics/delivery and update `Dala.PubSub` facade; add mixed legacy/contract tests. Align Spark pubsub DSL subscription wiring with tests.
3. Extend `Dala.Screen.Manager.dispatch` and add `Dala.Message.dispatch` for non-UI targets; add dead-target handling and legacy regression tests.
4. Add ingress classifier and route screen/component/device inbound paths through it; add opt-in screen/component delivery mode while preserving legacy tuple delivery; cover platform/device/JSON shapes with tests.
5. Add `Dala.Message.Trace`, internal-message spec/adapters, and documentation updates (`guides/event_model.md`, `guides/events.md`, `guides/screen_manager_pubsub.md`, `guides/screen_lifecycle.md`, `AGENTS.md` if workflow/gotcha additions are needed).
6. Run `mix format`, `mix credo --strict`, and targeted/full test suites; verify no native/protocol artifacts changed.

Rollback: all changes are additive Elixir modules/functions and opt-in modes; revert commits to restore prior behavior. No persisted data or wire-format migration required.

## Open Questions

- None blocking. Exact public function names (e.g. `publish/4-5`, `dispatch/2` overload) can be finalized during implementation without changing spec behavior.

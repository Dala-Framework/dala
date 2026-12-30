# Proposal

## Why

Dala already has two messaging primitives (`Dala.Message` for contract traffic and `Dala.Event` for UI events), but everyday screen-to-screen, screen-to-service, and screen-to-component communication is still awkward:

- `Dala.Screen` does not expose `Dala.Screen.Manager.dispatch/2` on its public facade, and sending a contract message requires callers to hand-build and validate a `%Dala.Message{}` every time.
- Non-UI processes must know whether to call `Dala.Screen.Manager.dispatch/2` or `Dala.Message.dispatch/2`; `Dala.Message.dispatch/2` cannot address a screen by name or id.
- There is no reply/correlation helper even though the message contract has `meta.reply_to` and `meta.correlation_id`.
- Canonical message handlers are inconsistent: screens opt into `handle_info({:dala_message, ...})` matching, components only have `handle_info/2`, and there is no first-class way for a component to emit a semantic event/message to its owner screen.
- `target: {:component, id}` is documented for widget events, but the runtime scope never populates component ancestry for active components, and components have no canonical `handle_event/4` handler. Components also have no context (owner screen pid / component id) exposing screen communication.

This change closes those gaps using the existing message and event contracts, without changing native wire formats or breaking legacy handlers.

## What Changes

- **Unified screen addressing & sending**: expose `Dala.Screen.dispatch/2` and add `Dala.Screen.send_message/3-4` for screen targets (pid/id/name), building a validated `:dispatch` message and returning deterministic target/validation errors.
- **Non-UI → screen targets on the message API**: extend `Dala.Message.dispatch/2` and `Dala.Message.emit/2` to accept `{:screen, identifier}` targets so services/workers can address screens with the same API they use for pids/via targets.
- **Request/reply support**: add `Dala.Message.reply/3-4`, resolving `meta.reply_to` (pid, registered name, `{:via, ...}`, or `{:screen, identifier}`) and preserving `meta.correlation_id`; `send_message`/`Message.send` accept `reply_to:` and `correlation_id:` convenience options.
- **Unified message callbacks for screens and components**: add an optional `handle_message/2` callback to `Dala.Screen` and `Dala.Ui.NativeView`. When implemented, it receives canonical `%Dala.Message{}` structs; otherwise existing `handle_info/2` behavior is preserved. A message is never delivered to both callbacks.
- **Component communication context**: give component sockets owner screen/component identity; add `Dala.Component.emit/3-4` (component → owner screen/other target as a canonical message) and `Dala.Component.send_message/4-5` (screen → active component by id). Screen receives component events through `handle_message/2` or fallback `handle_info/2`.
- **Component-targeted UI events**: resolve `target: {:component, id}` against active component instances registered for the screen (in addition to ancestor chain), deliver canonical `{:dala_event, %Address{}, event, payload}` envelopes to the component process, and support optional `handle_event/4` in `Dala.Ui.NativeView` (falling back to `handle_info/2` for modules without it). Native component string event callbacks (`handle_event/3`) remain unchanged.
- **Component id uniqueness and lookup**: enforce one active component per `{screen_pid, id}` across modules and add lookup-by-id so screen-to-component addressing is deterministic.
- **Docs/tests**: update message bus, screen manager/PubSub, event model, and events guides; add compatibility, trace-once, lifecycle/dead-target, and bidirectional screen/component communication tests.

Additive and non-breaking: existing raw dispatch, legacy `handle_info/2`, `message_delivery: :legacy | :envelope`, native component events, and identical `Dala.Event` envelopes keep working. No native protocol/NIF changes.

## Capabilities

### New Capabilities

- `ui-component-messaging`: Stateful UI component identity/context, screen↔component contract messaging, component-to-screen semantic event emission, and canonical component-targeted UI event handlers.

### Modified Capabilities

- `message-bus`: Adds screen-addressed dispatch helpers (`Dala.Screen.dispatch/2`, `send_message`), `{:screen, identifier}` non-UI targets, reply/correlation messaging, optional `handle_message/2` delivery for screens/components, and trace/lifecycle guarantees for these paths.

## Impact

- Affected code: `lib/dala/screen.ex`, `lib/dala/screen/screen.ex`, `lib/dala/screen/manager.ex`, `lib/dala/message.ex`, `lib/dala/message/source.ex` (only if context helpers are needed), `lib/dala/socket.ex`, `lib/dala/ui/native_view.ex`, `lib/dala/ui/native_view/server.ex`, `lib/dala/ui/native_view/registry.ex`, `lib/dala/component.ex`, `lib/dala/component_registry.ex`, `lib/dala/event/target.ex`, `lib/dala/ui/event_registry.ex`, plus tests and guides.
- APIs: additive functions/callbacks and one target form extension; no existing arities or return contracts changed. Incompatible additions (not breaking): `{:screen, identifier}` target support in `Message.dispatch/emit`, component id uniqueness across modules per screen (previously only enforced per `{id, module}`).
- Systems: Elixir runtime only — binary render protocol, NIFs, Swift/Kotlin/ObjC unchanged.
- Risk: handler duplication or missed deliveries if a module implements both `handle_message/2` and `handle_info/2`; mitigated by an explicit precedence rule (canonical envelope goes to `handle_message/2` only) with regression tests. Risk of stale component targets; mitigated by registry lookup at render-time and component lifecycle reconciliation.

# Proposal

## Why

UI events already have a canonical envelope (`{:dala_event, %Dala.Event.Address{}, event, payload}`), but messages crossing process boundaries are fragmented: `Dala.PubSub` broadcasts arbitrary terms, screen dispatch sends raw terms, device/platform results use ad-hoc tuples, and framework-internal messages (`{:component_changed, ...}`, `{:dala_file_result, ...}`, etc.) are undocumented. UI processes and non-UI processes therefore lack one stable, inspectable contract, making routing brittle, pattern matches collision-prone, and internal API changes risky.

## What Changes

- Introduce a canonical message contract (versioned envelope with source, channel/kind, event, payload, and metadata) for Elixir process-to-process messaging between UI screens/components and non-UI services/workers, with validation and matching helpers. Existing `{:dala_event, ...}` UI event envelopes remain valid and are bridged to/from the new envelope.
- Extend `Dala.PubSub` with typed topics and contract-aware publish/subscribe that deliver canonical messages, while keeping existing raw-term `subscribe/unsubscribe/broadcast/broadcast_from` behavior unchanged as the compatibility path.
- Extend screen/process dispatch (`Dala.Screen.Manager.dispatch`, `Dala.Screen.dispatch`) to accept and deliver contract envelopes with deterministic target errors, while continuing to deliver legacy raw terms unchanged.
- Normalize native/device-originated messages at the Elixir ingress boundary (device lifecycle, permissions, camera/location/notifications/webview/etc.) into the canonical envelope for routing, tracing, and bus consumption, preserving legacy tuple delivery to existing `handle_info/2` handlers by default and offering opt-in canonical delivery.
- Route/document framework-internal process messages through the contract (or explicit adapters) with stable shapes, test coverage, and lifecycle cleanup when subscribers or screens terminate.
- Additive and non-breaking: no native wire-protocol or NIF changes; existing public APIs and user handler shapes continue to work during migration.

## Capabilities

### New Capabilities

- `message-bus`: Canonical process messaging contract, typed PubSub topics, UI↔UI and UI↔non-UI dispatch, native/device message normalization, compatibility guarantees, and lifecycle/trace behavior.

### Modified Capabilities

<!-- None. No existing spec requirements change. -->

## Impact

- Affected code: `lib/dala/pubsub.ex`, `lib/dala/platform/pub_sub.ex`, `lib/dala/screen/screen.ex`, `lib/dala/screen/manager.ex`, `lib/dala/screen.ex`, `lib/dala/event/*`, `lib/dala/device/*`, `lib/dala/platform/{permissions,notify,settings,linking}.ex`, `lib/dala/ui/embedded/webview.ex`, `lib/dala/ui/feedback/alert.ex`, `lib/dala/ui/native_view/server.ex`, `lib/dala/spark/*` (PubSub wiring), plus tests and guides.
- APIs: additive `Dala.Message` (or equivalent) envelope module, new contract-aware PubSub and dispatch functions; existing raw PubSub/dispatch/device tuple shapes preserved.
- Systems: Elixir-side only — no changes to binary render protocol, NIF declarations, or native Swift/Kotlin/ObjC code.
- Risk: double delivery or changed handler shapes could break existing screens. Mitigation: legacy delivery remains default, contract delivery is opt-in, and compatibility tests cover raw PubSub, raw dispatch, device tuple results, and UI event envelopes.

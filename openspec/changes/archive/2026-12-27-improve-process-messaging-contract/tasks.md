# Tasks

## 1. Message envelope contract

- [x] 1.1 Add `Dala.Message` and `Dala.Message.Source` envelope structs with versioned fields, typed topic validation, non-raising builders (`new/1`, `new!/1`), and helpers (`envelope?/1`, `match?/2`, `to_map/1`, `format/1`); verify with ExUnit tests covering field preservation, identification/matching, non-envelope terms, invalid field rejection with no delivery, and no atom creation from runtime strings.
- [x] 1.2 Add UI event interop (`from_event/1`, `to_event/1`) preserving `Dala.Event.Address` fields, event name, and payload losslessly; verify with tests for round-trip conversion, non-event passthrough/non-misclassification, and regression coverage that `Dala.Event.dispatch/4` behavior is unchanged.
- [x] 1.3 Document the envelope shape, validation rules, helpers, and UI event interop in module docs and `guides/event_model.md` (or a new `guides/message_bus.md` linked from it); verify documented examples/names match the implemented functions.

## 2. Typed PubSub topics and contract delivery

- [x] 2.1 Extend `Dala.Platform.PubSub` and `Dala.PubSub` facade with typed topic validation, opt-in envelope delivery subscription (`subscribe/3` with delivery mode), and contract publish (`publish/4-5`) that wraps envelopes and delivers `{:dala_message, %Dala.Message{}}` only to envelope subscribers; verify with tests for contract publish delivery, mixed raw/envelope subscribers on one topic, legacy raw subscribe/broadcast/sender-exclusion unchanged, unsubscribe stopping delivery, invalid topic errors, subscriber counts, and dead-subscriber cleanup.
- [x] 2.2 Align Spark `pubsub` DSL subscription wiring so declared subscriptions actually subscribe/unsubscribe during mount/terminate, handler clauses are scoped to declared subscriptions instead of forwarding all messages, legacy handler-shaped delivery remains the default, and envelope delivery is opt-in; verify with DSL compilation/runtime tests for default and envelope modes and update `guides/spark_dsl.md`/`guides/screen_manager_pubsub.md` DSL docs accordingly.
- [x] 2.3 Update `guides/screen_manager_pubsub.md` (and module docs) for typed topics, contract publish/subscribe, raw compatibility path, and migration guidance; verify documented API names and examples match the implementation.

## 3. UI and non-UI dispatch contract

- [x] 3.1 Extend `Dala.Screen.Manager.dispatch/2` and `Dala.Screen.Screen.dispatch/2` to accept and deliver validated `%Dala.Message{}` envelopes as `{:dala_message, %Dala.Message{}}` while keeping raw-term dispatch unchanged, and return deterministic errors for unknown or dead targets (cleaning stale ETS entries best-effort); verify with tests for non-UI process -> named/id/pid screen envelope delivery, legacy raw dispatch regression, unknown/dead target errors, and terminated screen cleanup.
- [x] 3.2 Add `Dala.Message.dispatch/2` (plus documented fire-and-forget log-and-drop helper) for screen/component -> non-UI targets resolved via pid, registered name, or `{:via, mod, key}`, validating envelopes and returning `:ok | {:error, reason}` without crashing on dead/unknown targets; verify with tests for each target form, invalid envelope rejection, and unknown/dead/invalid target failure handling.
- [x] 3.3 Document contract dispatch for UI↔UI and UI↔non-UI targets and compatibility with raw screen dispatch in `guides/message_bus.md` and `guides/screen_manager_pubsub.md`; verify examples match implemented APIs and tests.

## 4. Native and device message normalization

- [x] 4.1 Implement `Dala.Message.Ingress` classification/adapter mapping known native/device shapes (device lifecycle, iOS/Android events, permissions, camera/media, location, notifications, push tokens, storage, webview, alert, settings, linking, bluetooth, wifi, clipboard, biometric, scan/nfc/motion, file/launch JSON payloads) to canonical envelopes, with safe existing-atom decoding and passthrough for unknown/malformed terms; verify with table-driven unit tests for every documented shape, malformed/unknown passthrough, and no new atoms created from runtime JSON strings.
- [x] 4.2 Route `Dala.Screen` inbound native/device messages through ingress and add per-screen delivery mode (`use Dala.Screen, message_delivery: :envelope`, default `:legacy`) so default handlers receive existing legacy tuples and opted-in handlers receive only `{:dala_message, %Dala.Message{}}`, with framework/internal clauses remaining internal; verify with tests for default legacy tuples, opted-in canonical-only delivery, mixed legacy/opted-in screens with no duplicate delivery, malformed input safety, and internal messages not reaching user handlers; update `guides/screen_lifecycle.md`/`guides/events.md` for the opt-in mechanism.
- [x] 4.3 Route `Dala.Ui.NativeView.Server` inbound messages and device fan-out (`Dala.Device.Device`, `Dala.Device.Ios`, `Dala.Device.Android`) through ingress normalization with opt-in envelope delivery alongside legacy tuples; verify with tests for component inbound normalization and state-change notification behavior, device fan-out legacy and envelope modes, and dead subscriber cleanup.
- [x] 4.4 Add `Dala.Message.Trace` opt-in ETS-based tracing for publish/dispatch/ingress messages with filters, doing no work or allocation when disabled; verify with tests that enabled tracers receive kind/source/channel/event/payload, filters work, and disabled tracing emits no trace messages or table allocation; document tracing and dev inspection usage in `guides/message_bus.md`.

## 5. Internal framework message contract and integration

- [x] 5.1 Add `Dala.Message.Internal` documented shapes/adapters for component-change notifications, back navigation, launch notifications, file results, hot-reload triggers, and screen lifecycle signals; keep framework handling before user callbacks; verify with tests pinning internal shapes/adapters, component-change re-render behavior, and that internal messages are not exposed as user contract messages; document internal shapes in `guides/message_bus.md` or `guides/event_model.md`.
- [x] 5.2 Run integration/regression checks spanning all groups: `mix format --check-formatted`, `mix credo --strict`, and targeted plus full `mix test`; verify raw PubSub, raw dispatch, device tuple results, UI event envelopes, and existing screen tests still pass, and confirm `git diff --name-only` shows no changes to `priv/protocol`, NIF/native files, or render wire code.

## Workflow follow-up

- Archive the change after implementation/review requirements are satisfied and verify the archived result.

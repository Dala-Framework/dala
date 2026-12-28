# Native UI Bridge Specification

## Purpose

Define the runtime contract between native UI code and Elixir so interactions, event handler lifecycles, render updates, and native component callbacks behave predictably and consistently across iOS and Android.

## Requirements

### Requirement: Native UI interactions are delivered as canonical events
All native-originated UI interactions SHALL be delivered to Elixir as canonical `{:dala_event, %Address{}, event, payload}` envelopes whose address identifies the screen, component path, widget kind, widget id, instance, and render generation, and whose event and payload reflect the interaction type.

#### Scenario: Tap interaction delivered canonically
- **WHEN** a user taps a widget with an `on_tap` handler
- **THEN** the target receives `{:dala_event, address, :tap, payload}` with matching widget kind, widget id, and current render generation

#### Scenario: Value change delivered with payload
- **WHEN** a text field, toggle, slider, picker, or segmented control changes value
- **THEN** the target receives a `:change` (or component-specific event) envelope carrying the typed value

#### Scenario: Gesture, scroll, and composition events delivered
- **WHEN** a widget configured with gesture, scroll, or IME composition handlers fires
- **THEN** the target receives the documented event atom and payload shape rather than a generic tap

### Requirement: Legacy shapes are an opt-in Elixir shim only
Legacy `{:tap, tag}` and `{:change, tag, value}` delivery SHALL be available only through an explicit Elixir compatibility shim and SHALL NOT be the default native delivery shape; enabling the shim MUST NOT cause the same interaction to be delivered twice.

#### Scenario: Default delivery is canonical only
- **WHEN** a screen uses default event handling and a native tap occurs
- **THEN** the screen receives only the canonical envelope, not a legacy tuple

#### Scenario: Legacy shim translates without duplication
- **WHEN** a screen opts into legacy event shapes and a native tap occurs
- **THEN** the screen receives one legacy tuple and no canonical envelope for that interaction

### Requirement: Event registrations follow a stable generation-scoped lifecycle
Event handler registrations SHALL be derived from the rendered tree and replaced atomically per render generation, SHALL never reuse a previously issued registration identity, and SHALL be updated by patch frames for inserted, replaced, changed, and removed nodes.

#### Scenario: Handler is registered for an inserted node
- **WHEN** a patch frame inserts a node with an event handler
- **THEN** a native interaction on that node delivers to the new handler without requiring a full-tree render

#### Scenario: Handler is removed with its node
- **WHEN** a node with a handler is removed or its handler prop is cleared
- **THEN** subsequent native callbacks for the old registration are dropped and do not reach any handler

#### Scenario: Stale registration identity cannot hit a new handler
- **WHEN** a native callback referencing a registration from an earlier render arrives after a new render
- **THEN** it is rejected as stale and never delivered to a different handler

#### Scenario: Concurrent render and event
- **WHEN** an event fires while a new render replaces the registrations
- **THEN** the event is either delivered to its original handler in the original generation or dropped as stale, and no crash or misrouting occurs

### Requirement: Stale and post-unmount events are dropped safely
Events SHALL carry their render generation and SHALL be dropped when they belong to an older generation than the target's current generation; events for an unmounted screen or component SHALL be dropped without crashing native code or the BEAM.

#### Scenario: Event from prior generation ignored
- **WHEN** an in-flight event from an old render generation reaches a screen after a newer render
- **THEN** it is dropped before reaching user handler code

#### Scenario: Event after teardown
- **WHEN** a screen or component terminates while native interactions are still possible
- **THEN** its registrations are invalidated and late callbacks are ignored safely

### Requirement: Native render updates are lossless and ordered
The native layer SHALL apply full-tree and patch updates in render order, MUST coalesce pending updates to the latest state instead of dropping updates inside a throttle window, and MUST fall back to a full-tree render when patch application fails.

#### Scenario: Rapid updates converge to latest state
- **WHEN** Elixir sends several renders faster than the native display frame rate
- **THEN** the final visible UI matches the latest render and no intermediate state is permanently lost

#### Scenario: Out-of-order or stale frame rejected
- **WHEN** a native layer receives a render frame older than one already applied
- **THEN** it rejects that frame without modifying the retained tree or UI

#### Scenario: Patch failure triggers full render
- **WHEN** a patch frame cannot be applied on either platform
- **THEN** the renderer falls back to a full-tree render and the UI reflects the intended state

#### Scenario: Native callback does not deadlock render
- **WHEN** receiving an update synchronously triggers native work that calls back into the bridge
- **THEN** the render call completes without deadlock or corrupted retained state

### Requirement: Native component events are typed and lifecycle-safe
Events from native component views (`native_view` and plugin components) SHALL be delivered to the owning component process with decoded structured payloads, SHALL NOT create atoms from runtime data, and SHALL be rejected safely when malformed or when the component has unmounted.

#### Scenario: Native component event with JSON payload
- **WHEN** a native component sends an event with a JSON object payload
- **THEN** the owning component receives the event name and decoded map payload

#### Scenario: Malformed component payload
- **WHEN** a native component sends malformed payload data
- **THEN** the event is dropped or delivered with a safe empty/error payload without crashing the component process or leaking atoms

#### Scenario: Component unmounted before event delivery
- **WHEN** a native component sends an event after its process has terminated
- **THEN** the event is dropped and the component handle is released without error

### Requirement: Every documented native interaction has a working sender
Each interaction type documented for native UI components SHALL have an implemented native-to-Elixir sender on both iOS and Android; no documented interaction may be silently discarded by a placeholder or stub implementation.

#### Scenario: Gesture event on both platforms
- **WHEN** a user performs a long press, double tap, or swipe on a supported widget on iOS or Android
- **THEN** Elixir receives the corresponding canonical gesture event with the documented payload

#### Scenario: Scroll and composition event on both platforms
- **WHEN** a scroll or IME composition event occurs on iOS or Android
- **THEN** Elixir receives the corresponding canonical event with the documented payload fields

#### Scenario: Interaction parity
- **WHEN** the same widget and interaction are exercised on iOS and Android
- **THEN** both platforms deliver the same event atom and equivalent payload semantics

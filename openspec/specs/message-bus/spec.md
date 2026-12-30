# Message Bus Specification

## Purpose

Define one canonical, inspectable contract for messages exchanged between UI processes and non-UI processes in Dala, spanning typed PubSub, screen dispatch, native/device ingress, and compatibility with existing handler shapes.

## Requirements

### Requirement: Canonical process message envelope
The system SHALL represent contract messages exchanged between Dala processes (UI screens/components and non-UI services or workers) in one versioned envelope carrying message kind, source identity, channel/topic, event name, payload, and optional metadata. Helpers SHALL build, validate, identify, match by source/kind/channel/event, and format these envelopes, and SHALL distinguish them from arbitrary process messages without mistaking other terms for envelopes.

#### Scenario: Envelope carries contract fields
- **WHEN** a non-UI service builds a contract message with kind, source, channel, event, payload, and metadata and sends it to a UI process
- **THEN** the recipient receives the versioned envelope with all fields preserved

#### Scenario: Matching and identification
- **WHEN** a handler receives a contract envelope and checks it with the message helpers
- **THEN** identification succeeds, matching by source, kind, channel, or event returns true only for matching envelopes, and arbitrary non-envelope terms are classified as non-messages

### Requirement: Envelope validation
The system SHALL validate message envelope fields when messages are built or sent. Missing or malformed kind, source, channel, or event fields SHALL produce an error result and prevent delivery rather than raising or silently sending, while valid envelopes from any supported producer SHALL be accepted.

#### Scenario: Invalid envelope rejected
- **WHEN** a caller builds or sends a message with a missing or invalid kind, source, channel, or event
- **THEN** the operation returns an error result and no message is delivered to the target

#### Scenario: Valid envelope accepted
- **WHEN** a caller builds and sends an envelope with valid required fields
- **THEN** validation succeeds and the message is delivered to its target

### Requirement: UI event envelope interoperability
Existing canonical UI event envelopes SHALL remain valid and unchanged for event handlers. UI events SHALL convert losslessly into process messages and back, so UI events can be published, dispatched, traced, and matched through the same contract while legacy event delivery and matching behavior continues to work.

#### Scenario: UI event converts to process message
- **WHEN** a canonical UI event containing its address, event name, and payload is converted to a process message
- **THEN** the resulting message preserves the address fields, event name, and payload, and converting back yields the original UI event

#### Scenario: UI event published on the contract
- **WHEN** a UI event is published or dispatched through the contract to an opted-in subscriber
- **THEN** the subscriber receives the canonical envelope with the UI event's address, event, and payload intact

#### Scenario: Non-event term not misclassified
- **WHEN** a legacy or arbitrary tuple that is not a canonical UI event is passed to the interop helpers
- **THEN** it is not converted or misidentified as a UI event

### Requirement: Typed PubSub topics and contract publish/subscribe
PubSub SHALL support typed, namespaced topics and contract-aware publish/subscribe that deliver canonical message envelopes to subscribers that opt in, including sender exclusion, unsubscribe, topic validation, and subscriber counts. Legacy raw-term topic subscribe/broadcast calls and raw message bodies SHALL continue to behave unchanged.

#### Scenario: Contract publish delivers envelope
- **WHEN** a publisher publishes a contract message to a typed topic and a process subscribed to that topic for contract delivery
- **THEN** the subscriber receives a canonical envelope containing the topic, event name, payload, and source

#### Scenario: Legacy raw PubSub unchanged
- **WHEN** a process uses the legacy subscribe and broadcast operations with a binary topic and arbitrary term
- **THEN** it receives the exact term that was broadcast, with existing unsubscribe and sender-exclusion behavior preserved

#### Scenario: Sender exclusion and unsubscribe
- **WHEN** a contract publish excludes the sender or a subscriber unsubscribes
- **THEN** the excluded or unsubscribed process receives no envelope while other contract subscribers still receive it

#### Scenario: Invalid topic rejected
- **WHEN** a caller uses a malformed typed topic with the contract PubSub operations
- **THEN** the operation returns an error result and does not register or deliver on that topic

### Requirement: UI and non-UI dispatch contract
UI and non-UI processes SHALL be able to dispatch contract messages to screens addressed by pid, screen name, or screen id, and screens/components SHALL be able to dispatch contract messages to non-UI targets addressed by pid, registered name, or via tuple. Unresolvable or dead targets SHALL produce a deterministic error or logged drop without crashing the sender.

#### Scenario: Non-UI process dispatches to named screen
- **WHEN** a non-UI worker dispatches a contract message to a running screen by its screen name or id
- **THEN** the screen process receives the canonical envelope for handling

#### Scenario: Screen dispatches to non-UI target
- **WHEN** a screen or component dispatches a contract message to a non-UI worker by pid, registered name, or via tuple
- **THEN** the worker receives the canonical envelope

#### Scenario: Unknown or dead screen target
- **WHEN** a caller dispatches a contract message to a screen name, id, or pid that does not resolve to a live screen
- **THEN** the call returns a not-found or dead-target error result and does not send to a dead process

#### Scenario: Unknown or dead non-UI target
- **WHEN** a caller dispatches a contract message to an unregistered, dead, or invalid non-UI target
- **THEN** resolution fails, the failure is logged, and the caller is not crashed

#### Scenario: Legacy raw screen dispatch unchanged
- **WHEN** a caller uses the existing raw message dispatch with an arbitrary term
- **THEN** the term is delivered to the screen's message handler exactly as before

### Requirement: Native and device message normalization
Native- and device-originated messages entering the Elixir runtime SHALL be normalized into canonical process message envelopes identifying a native/device source, subsystem channel, event, and payload, covering device lifecycle, permissions, camera/media, location, notifications, storage, webview, alert, and hardware results without changing native wire payloads. Unknown or malformed native input SHALL be handled safely without crashing screens or creating atoms from runtime data.

#### Scenario: Device lifecycle event normalized
- **WHEN** a native or device lifecycle event arrives at the Elixir runtime
- **THEN** contract-aware consumers observe a canonical envelope with a native/device source, the subsystem channel, event name, and payload

#### Scenario: Platform API result normalized
- **WHEN** a platform API result such as a permission, media, location, notification, webview, alert, or hardware result arrives
- **THEN** it is classified into a canonical envelope with the corresponding subsystem channel and payload

#### Scenario: Malformed or unknown native input handled safely
- **WHEN** a native message has malformed payload data or an unknown event shape
- **THEN** the runtime does not crash, does not convert runtime strings into new atoms, and either passes the term through to the legacy handler or reports a safe error

### Requirement: Legacy delivery compatibility and opt-in canonical delivery
Normalized native and device messages SHALL preserve legacy tuple delivery to existing screen handlers by default, while screens and components SHALL be able to opt in to canonical envelope delivery. A message SHALL NOT be delivered to the same handler in both legacy and canonical shapes.

#### Scenario: Default legacy handler shape preserved
- **WHEN** a screen has not opted in to canonical messages and a normalized device or platform message arrives
- **THEN** the screen's existing message handler receives the legacy tuple shape exactly as before

#### Scenario: Opted-in canonical delivery only
- **WHEN** a screen or component has opted in to canonical message delivery and a normalized message arrives
- **THEN** its handler receives only the canonical envelope and not the legacy tuple

#### Scenario: Mixed screens receive their own shape
- **WHEN** one legacy screen and one opted-in screen are active for the same normalized event
- **THEN** the legacy screen receives the legacy shape and the opted-in screen receives the canonical envelope without duplicate delivery

### Requirement: Lifecycle cleanup for subscriptions and dispatch targets
Contract subscriptions and screen dispatch registrations SHALL be cleaned up when their process terminates: dead subscribers SHALL receive no further deliveries, subscriber counts SHALL reflect live subscribers, and dispatch to a terminated screen SHALL report not-found instead of sending to a dead process. Explicit unsubscribe SHALL stop delivery immediately.

#### Scenario: Dead subscriber cleaned up
- **WHEN** a process subscribed to a contract topic terminates
- **THEN** subscriber counts reflect only live subscribers and later publishes do not target the dead process

#### Scenario: Terminated screen no longer addressable
- **WHEN** a screen terminates and a caller dispatches a contract message to its previous name, id, or pid
- **THEN** dispatch reports not-found or dead-target instead of sending to the terminated process

#### Scenario: Explicit unsubscribe stops delivery
- **WHEN** a process unsubscribes from a contract topic
- **THEN** subsequent publishes to that topic are not delivered to that process

### Requirement: Contract tracing and developer inspection
Contract messages published or dispatched through the message bus SHALL be observable by opt-in tracing and developer inspection with their kind, source, channel, event, and payload, while tracing disabled SHALL add no trace messages or subscriber-buffer allocation.

#### Scenario: Tracing enabled observes contract messages
- **WHEN** tracing is enabled and a contract message is published or dispatched through the bus
- **THEN** the tracing subscriber receives the message's kind, source, channel, event, and payload

#### Scenario: Tracing disabled stays silent and cheap
- **WHEN** tracing is not enabled and contract messages flow through the bus
- **THEN** no trace messages are generated and no tracer subscriber buffer is allocated

### Requirement: Internal framework message contract
Framework-internal process messages between screens and components SHALL have documented, stable shapes or adapters through the contract, including component-change notifications, back navigation requests, launch notifications, hot-reload triggers, and screen lifecycle signals, while preserving existing screen behavior and not surfacing internal messages as user contract messages.

#### Scenario: Component change notification behavior preserved
- **WHEN** a component process changes its state and notifies its parent screen
- **THEN** the screen re-renders as before and the notification's shape matches the documented internal contract

#### Scenario: Internal messages stay internal
- **WHEN** framework-internal messages flow between framework processes
- **THEN** they are not exposed to user handlers as public contract messages unless explicitly documented

#### Scenario: Internal contract coverage
- **WHEN** the internal message contract is verified in tests
- **THEN** documented internal message shapes and adapters are covered so incompatible changes fail the suite

### Requirement: Screen facade supports contract and raw dispatch
The public screen API SHALL expose dispatch to active screens by pid, id, or name, accepting raw terms or canonical contract messages with the same validation and deterministic target errors as the screen manager. Raw terms SHALL keep legacy delivery unchanged, and contract envelopes SHALL be delivered to screen message handlers.

#### Scenario: Screen facade dispatches contract message
- **WHEN** a caller dispatches a valid contract message through the public screen API to an active screen by name, id, or pid
- **THEN** the target screen receives the canonical envelope and the call returns success

#### Scenario: Screen facade dispatch errors
- **WHEN** a caller dispatches to an unknown screen or sends an invalid contract message
- **THEN** the call returns a deterministic not-found/dead-target or validation error and nothing is delivered

#### Scenario: Legacy raw screen dispatch preserved
- **WHEN** a caller dispatches an arbitrary raw term through the public screen API
- **THEN** the screen receives that exact term through its legacy message path as before

### Requirement: Ergonomic screen message sending with source identity
Screens SHALL be able to send a validated dispatch message to another screen by providing target, event name, optional payload, and options without hand-building an envelope. The message source SHALL default to the calling screen's identity when called from a screen process, and callers SHALL be able to override source and metadata including reply-to and correlation id. Invalid input SHALL return an error without delivery.

#### Scenario: Screen sends event message to another screen
- **WHEN** a screen sends an event with payload to another active screen by name, id, or pid
- **THEN** the target receives a canonical dispatch envelope carrying the event, payload, and a source identifying the sending screen

#### Scenario: Source and metadata override
- **WHEN** a caller sends a screen message with explicit source or metadata options
- **THEN** the delivered envelope uses those values, including reply-to and correlation id when provided

#### Scenario: Invalid send arguments rejected
- **WHEN** a caller sends a screen message with a missing/invalid event, invalid meta, or unknown screen target
- **THEN** the call returns an error and no message is delivered

### Requirement: Non-UI processes can address screens through the message API
The canonical message dispatch and fire-and-forget emit operations SHALL accept a screen target form carrying a screen identifier (name, id, or pid) in addition to pid, registered name, and via targets. Screen targets SHALL resolve through active screen registration and return not-found or dead-target errors rather than sending to a terminated screen.

#### Scenario: Service dispatches to screen target form
- **WHEN** a non-UI process dispatches a contract message to a screen target containing a running screen's name, id, or pid
- **THEN** the screen process receives the canonical envelope

#### Scenario: Fire-and-forget emit to missing screen
- **WHEN** a non-UI process emits a contract message to a screen target that does not resolve to a live screen
- **THEN** the failure is logged and dropped, the caller is not crashed, and emit returns success

### Requirement: Contract request/reply and correlation
The message API SHALL support replying to a received contract message by sending a new validated message to the original message's reply-to target while preserving its correlation id. Reply-to targets SHALL accept the same target forms as dispatch, including screen targets. Replies to invalid or missing reply-to metadata SHALL return an error and not deliver.

#### Scenario: Reply reaches original sender
- **WHEN** a recipient receives a contract message with reply-to metadata and replies with an event and payload
- **THEN** the original sender receives a canonical envelope with the reply event/payload and the same correlation id as the request

#### Scenario: Reply through screen target
- **WHEN** a non-UI process receives a request whose reply-to is a screen identifier and replies
- **THEN** the resolved screen receives the reply envelope with preserved correlation id

#### Scenario: Missing reply-to rejected
- **WHEN** a caller invokes reply on a message without reply-to metadata
- **THEN** the call returns an error and no message is delivered

### Requirement: Screens handle canonical messages through handle_message/2
Screens SHALL support an optional `handle_message/2` callback receiving unwrapped `%Dala.Message{}` structs and the socket. Canonical message envelopes SHALL go to `handle_message/2` only when implemented; screens without it SHALL keep existing `handle_info/2` delivery, and callback socket changes SHALL run normal navigation/render processing.

#### Scenario: handle_message receives canonical envelope exactly once
- **WHEN** a screen implements `handle_message/2` and receives a contract message from another screen or non-UI process
- **THEN** `handle_message/2` receives the `%Dala.Message{}` struct and socket once, and `handle_info/2` is not called for that envelope

#### Scenario: Fallback to handle_info preserved
- **WHEN** a screen does not implement `handle_message/2` and receives a canonical envelope
- **THEN** its existing `handle_info/2` receives the envelope shape according to its message delivery mode as before

#### Scenario: Legacy device delivery unaffected
- **WHEN** a legacy-mode screen without `handle_message/2` receives a native/device message
- **THEN** it receives the legacy tuple shape exactly as before

#### Scenario: State change from handle_message re-renders
- **WHEN** a screen's `handle_message/2` assigns new state and returns a noreply result
- **THEN** the screen applies navigation actions and re-renders when rendering is enabled

### Requirement: New messaging paths trace once
Messages sent via screen send, non-UI screen-target dispatch/emit, reply, and component messaging SHALL be observable through contract message tracing with their kind, source, channel, event, and payload. Each successfully delivered message SHALL produce at most one trace entry; validation or target-resolution failures SHALL produce no trace entry.

#### Scenario: Reply and screen send are traced
- **WHEN** message tracing is enabled and a screen sends a message, a service dispatches to a screen target, or a recipient replies
- **THEN** a tracer receives one trace entry per delivered message with matching source, channel, event, payload, and correlation metadata

#### Scenario: Failed delivery is not traced
- **WHEN** a message send fails validation or target resolution
- **THEN** no delivered trace entry is emitted for that attempt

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

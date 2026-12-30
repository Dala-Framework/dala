# Spec Delta

## ADDED Requirements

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

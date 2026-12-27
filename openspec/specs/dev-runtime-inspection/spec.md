# Dev Runtime Inspection Specification

## Purpose

Provide a developer-facing runtime inspection surface for connected Dala apps so screen state, navigation, rendered UI, and emitted events can be observed and diagnosed without relying on screenshots.

## Requirements

### Requirement: Runtime screen snapshot
The system SHALL provide a runtime snapshot for a running Dala screen that includes the active screen identity, current assigns/state, navigation context, and current rendered UI tree.

#### Scenario: Snapshot of active screen
- **WHEN** a developer requests a runtime snapshot for a connected running Dala app
- **THEN** the system returns the active screen identity, current assigns/state, navigation context, and rendered UI tree from that running app

### Requirement: Rendered UI tree lookup
The system SHALL allow developers to locate rendered UI elements by visible text or component identifier within the current rendered UI tree.

#### Scenario: Find matching element
- **WHEN** a developer searches the current rendered UI tree for an existing text label or component identifier
- **THEN** the system returns the matching element locations and element details

#### Scenario: No matching element
- **WHEN** a developer searches the current rendered UI tree for a value that is not present
- **THEN** the system returns an empty result without crashing the running app

### Requirement: Event trace visibility
The system SHALL allow developers to observe Dala runtime events emitted by a running app during a debugging session.

#### Scenario: Observe emitted event
- **WHEN** event tracing is enabled for a debugging session and the running app emits a Dala event
- **THEN** the system makes the event's address, event name, and payload visible to the tracing session

#### Scenario: Tracing disabled
- **WHEN** event tracing is not enabled
- **THEN** the system does not require event delivery to allocate debug trace messages for tracing subscribers

### Requirement: Wait for runtime condition
The system SHALL provide a way to wait for an observable runtime condition on a connected Dala app with a bounded timeout.

#### Scenario: Condition becomes true
- **WHEN** a developer waits for a runtime condition and the condition becomes true before the timeout
- **THEN** the system returns the observed successful result

#### Scenario: Condition times out
- **WHEN** a developer waits for a runtime condition and the condition does not become true before the timeout
- **THEN** the system returns a timeout result that includes the last observed value

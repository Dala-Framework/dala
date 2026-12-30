# UI Component Messaging Specification

## Purpose

Lets stateful UI components exchange canonical messages with their owner screen and other processes, and receive canonical UI events addressed to them, while preserving existing native component callbacks and legacy message handling.

## Requirements

### Requirement: Component identity is available to component code
A mounted component's socket SHALL expose its owner screen pid and component id so component code can address its owner screen and other processes without relying on module state. Component ids SHALL be unique per screen across component modules.

#### Scenario: Component context is present during callbacks
- **WHEN** a component mounts or handles an event and inspects its socket context
- **THEN** it can obtain the owner screen pid and the component id that identifies it on that screen

#### Scenario: Duplicate component id on a screen rejected
- **WHEN** a screen renders a second active component with an id already used by another component on the same screen
- **THEN** registration fails with a duplicate-id error instead of creating an ambiguous target

### Requirement: Screens can send canonical messages to a component by id
A screen SHALL be able to resolve an active component on that screen by id and deliver a validated contract message to it. Unknown ids, dead components, and invalid messages SHALL return deterministic errors without crashing the sender, and delivery SHALL target the active component instance.

#### Scenario: Screen sends message to component by id
- **WHEN** a screen sends a valid contract message to an active component id on that screen
- **THEN** the component process receives the canonical message envelope

#### Scenario: Unknown or dead component target
- **WHEN** a caller targets a component id that does not exist on the screen or whose process has terminated
- **THEN** the call returns a not-found or dead-target error and no message is delivered

#### Scenario: Invalid component message rejected
- **WHEN** a caller sends an invalid contract message to a component
- **THEN** validation fails with an error and the component receives nothing

### Requirement: Components can emit canonical messages to their owner screen
A component SHALL be able to emit a semantic event or contract message to its owner screen (or an explicit valid target) using the canonical message contract. The delivered envelope SHALL identify the component as source and its component channel so the screen can distinguish component-originated traffic.

#### Scenario: Component emits event to owner screen
- **WHEN** a component emits an event with payload to its owner screen
- **THEN** the screen receives a canonical envelope whose source identifies the component and whose channel identifies the component id

#### Scenario: Component emit validation failure
- **WHEN** a component emits with an invalid/missing event or an unresolvable target
- **THEN** the emit returns or logs an error according to its delivery contract and does not crash the component

### Requirement: Component handles canonical messages through handle_message/2
Components SHALL support an optional `handle_message/2` callback receiving unwrapped `%Dala.Message{}` structs and the component socket. When implemented, canonical message envelopes SHALL be delivered to `handle_message/2` only and never also to `handle_info/2`; components without it SHALL keep existing `handle_info/2` delivery. A state change in either path SHALL notify the owner screen to re-render.

#### Scenario: handle_message receives canonical envelope
- **WHEN** a component implements `handle_message/2` and receives a canonical message from the screen or another process
- **THEN** `handle_message/2` receives the `%Dala.Message{}` struct and the socket, and `handle_info/2` is not called for that message

#### Scenario: Fallback to handle_info preserved
- **WHEN** a component does not implement `handle_message/2` and receives a canonical message envelope
- **THEN** its existing `handle_info/2` receives the envelope shape as before

#### Scenario: Component state change triggers screen refresh
- **WHEN** a component updates its socket while handling a canonical message
- **THEN** the owner screen receives the component-changed notification and re-renders so native props refresh

### Requirement: Widget UI events can target an active component by id
A widget event configuration SHALL resolve `{:component, id}` to an active component instance on the containing screen when that component is not an ancestor in a component chain. The component SHALL receive the canonical `{:dala_event, %Address{}, event, payload}` envelope, invoking an implemented `handle_event/4` callback, or falling back to `handle_info/2` delivery when absent. Existing native component `handle_event/3` string event delivery SHALL remain unchanged.

#### Scenario: Widget event delivered to component handle_event/4
- **WHEN** a widget is configured with a component target id and the user triggers its event while that component is active
- **THEN** the component's `handle_event/4` receives the canonical address, event name, and payload

#### Scenario: Component without handle_event/4 receives event via handle_info
- **WHEN** a component targeted by a widget event does not implement `handle_event/4`
- **THEN** its `handle_info/2` receives the canonical event envelope without crashing

#### Scenario: Component target missing or unmounted drops event safely
- **WHEN** a widget event targets a component id that is not active or has just unmounted
- **THEN** the event is dropped with a debug log and no process crashes

#### Scenario: Native component string events unchanged
- **WHEN** a native component view sends a string event name with a decoded payload
- **THEN** the component's existing `handle_event/3` receives the string and payload exactly as before

# UI Binary Protocol Specification

## Purpose

Define a single, versioned binary wire contract for transferring Dala UI trees and incremental patches from Elixir to Rust and native iOS/Android renderers, with strict validation and cross-language parity.

## Requirements


### Requirement: One canonical protocol definition
The protocol header, version (v5), opcodes, node-kind IDs, property tags, event property tags, event registration entries, render generation, and numeric encodings SHALL be defined once and shared by the Elixir encoder, Rust decoder, and native iOS/Android decoders so all implementations agree byte for byte.

#### Scenario: Golden vectors decode identically
- **WHEN** canonical protocol vectors are decoded by the Elixir encoder/decoder, Rust crate, and native platforms
- **THEN** all implementations produce the same node kinds, properties, event registrations, generations, and tree structure

#### Scenario: Table drift is detected
- **WHEN** a node kind, event type, or property tag is added or renumbered in one implementation but not the others
- **THEN** the protocol parity check fails with the divergent identifier

#### Scenario: Documentation matches the wire format
- **WHEN** the protocol guide is compared against the encoder and decoder behavior
- **THEN** headers, opcodes, tags, event types, generations, and size fields described in the guide match the implemented format

#### Scenario: Previous protocol version is rejected
- **WHEN** a decoder receives a v4 full-tree or patch payload
- **THEN** it returns an explicit unsupported-version error and leaves any retained state unchanged
### Requirement: Full-tree encoding is complete and self-consistent
A full-tree payload SHALL carry the declared node count, render generation, every node's identity, kind, layout hash, properties, event registrations, and child links, and decoding SHALL retain the entire tree and its registrations rather than only the root.

#### Scenario: Deep and wide trees round-trip
- **WHEN** a tree with multiple nesting levels and many siblings is encoded and decoded
- **THEN** every node is present with the correct parent/child relationships, kind, layout hash, and properties

#### Scenario: Tapped encoding preserves count and handlers
- **WHEN** a tree with nested nodes and multiple tap/change/gesture handlers is encoded
- **THEN** the declared node count equals the actual node count and every handler has a unique registration entry in the payload and tap list

#### Scenario: All catalog kinds are supported
- **WHEN** a node uses any component kind from the UI catalog
- **THEN** encoding and decoding preserve that kind without falling back to another node type
### Requirement: Property encoding is self-delimiting
Each encoded property SHALL identify its tag and length or fixed width so a decoder can skip an unknown tag without losing stream alignment, and every supported catalog property, including event properties, SHALL have a canonical encoding.

#### Scenario: Unknown property tag is skipped
- **WHEN** a decoder encounters a property tag it does not recognize
- **THEN** it skips the value using the encoded length or width and continues decoding the remaining properties

#### Scenario: Extended component properties round-trip
- **WHEN** nodes carry labels, options, URLs, placeholders, booleans, indices, JSON lists, and event registrations
- **THEN** encoding and decoding preserve those values on every implementation
### Requirement: Patch frames have unambiguous framing
A patch frame header SHALL declare the exact number of opcodes that follow, frame markers and patch opcodes SHALL be counted consistently between encoder and decoder, and unsupported opcodes SHALL produce an error.

#### Scenario: All patches in a frame are applied
- **WHEN** a frame containing multiple patches of different kinds is encoded and decoded
- **THEN** every patch in the frame is applied exactly once

#### Scenario: Empty and malformed frames
- **WHEN** an empty frame or a frame with an unknown opcode is decoded
- **THEN** an empty frame succeeds as a no-op and the unknown opcode returns an error
### Requirement: Field-masked patches cover canonical properties
Field-mask bits SHALL correspond to the canonical property tag registry, and changes to properties outside the legacy subset, including event handler properties, SHALL be represented as registration updates without being silently dropped.

#### Scenario: Patch changes extended properties
- **WHEN** a diff changes a property such as options, label, placeholder, disabled state, or an event handler
- **THEN** the encoded patch targets the correct property and the decoder applies it to the retained node and its registrations

#### Scenario: Patch mask and payload agree
- **WHEN** a decoder reads a field-masked patch
- **THEN** the fields present in the payload match the mask bits and no bytes are misread as another field
### Requirement: Decoding is bounds-safe and transactional
Decoders SHALL validate lengths, counts, offsets, and generation ordering before reading, return a structured error for truncated, malformed, or stale payloads, and leave the retained tree and registrations unchanged when a frame fails validation.

#### Scenario: Truncated payload
- **WHEN** a full-tree or patch payload is truncated at any byte boundary
- **THEN** decoding returns an error instead of panicking or reading out of bounds

#### Scenario: Failed patch frame does not corrupt state
- **WHEN** a patch frame fails partway through decoding
- **THEN** the previously retained tree and registrations remain intact and the caller receives an error

#### Scenario: Unsupported protocol version
- **WHEN** a payload declares a protocol version the decoder does not support
- **THEN** decoding returns an explicit version error
### Requirement: Render dispatch applies the protocol end to end
The renderer SHALL send a full tree for initial or empty-tree renders, send patches only when a valid retained tree exists, include event registration updates in every full-tree and patch render, forward applied updates to the native platform, and fall back to a full render when the platform cannot apply patches.

#### Scenario: Initial render of a screen
- **WHEN** a screen renders with no previously retained tree
- **THEN** the renderer sends a full-tree payload with its generation and event registrations rather than a patch against a missing root

#### Scenario: Incremental update reaches the platform
- **WHEN** a subsequent render produces patches
- **THEN** the platform receives the patch frame with its generation and registration updates and the Rust retained tree matches the patched UI state

#### Scenario: Platform lacks patch support
- **WHEN** the active native platform reports that patch application is unavailable
- **THEN** the renderer falls back to sending a full tree and the UI updates correctly

#### Scenario: Platform reports patch failure
- **WHEN** the platform rejects or fails to apply a patch frame
- **THEN** the renderer falls back to a full-tree render and reports the failure through the documented error path
### Requirement: Event registrations are first-class wire entries
The protocol SHALL encode event handler registrations as explicit per-node entries carrying a unique registration identity and canonical event kind, with the frame carrying the render generation, and SHALL support adding, updating, and removing registrations in patch frames.

#### Scenario: Full tree carries registration table
- **WHEN** a full-tree payload contains widgets with event handlers
- **THEN** decoding produces one registration entry per handler with the correct identity, event kind, and owning node identity

#### Scenario: Patch updates registrations
- **WHEN** a patch frame inserts a node with a handler, changes a handler, or removes a node
- **THEN** decoding adds, replaces, or removes the corresponding registration entries relative to the retained tree

#### Scenario: Event vocabulary is encoded canonically
- **WHEN** a node carries tap, change, focus, blur, submit, select, compose, long-press, double-tap, swipe, or scroll handlers
- **THEN** each handler is encoded with its canonical event kind and payload contract across all implementations
### Requirement: Render frames carry a monotonic generation
Every full-tree and patch payload SHALL carry a monotonically increasing render generation, and native platforms SHALL reject frames whose generation is older than the currently applied generation.

#### Scenario: Newer frame supersedes older
- **WHEN** native receives a frame with a generation greater than the applied generation
- **THEN** it applies the frame atomically and records the new generation

#### Scenario: Older frame is ignored
- **WHEN** native receives a frame with a generation less than or equal to the applied generation
- **THEN** it rejects the frame without modifying the retained tree, registrations, or UI
### Requirement: Both native platforms implement full decoding and patch application
The iOS and Android native implementations SHALL both decode full v5 trees, apply v5 patch frames, maintain retained trees and event registrations, and report results through the same success/failure contract.

#### Scenario: Android applies a patch frame
- **WHEN** the Android renderer receives a valid v5 patch frame
- **THEN** it updates its retained tree and visible UI without requiring a full-tree fallback

#### Scenario: Registration state stays in sync across platforms
- **WHEN** the same sequence of full-tree and patch frames is applied on iOS and Android
- **THEN** both platforms retain equivalent node trees and event registrations

### Requirement: Widget value property carries a self-describing scalar value
The canonical protocol SHALL encode property tag 25 (`value` / `selected_value`) as a self-describing scalar covering UTF-8 strings, booleans, signed integers, and finite floating-point numbers. The Elixir encoder, Rust decoder/retained tree, Android decoder, and iOS node parser SHALL preserve the original value and scalar type, and unsupported value types MUST fail encoding explicitly instead of being dropped.

#### Scenario: String value round-trips
- **WHEN** a widget carries a string `value` or `selected_value`
- **THEN** Elixir, Rust, Android, and iOS decode the same UTF-8 string

#### Scenario: Boolean value round-trips
- **WHEN** a toggle, switch, or checkbox carries a boolean `value`
- **THEN** every decoder preserves a boolean value rather than a stringified or empty value

#### Scenario: Numeric value round-trips
- **WHEN** a slider, progress indicator, date/time picker, or other widget carries an integer or floating-point `value`
- **THEN** every decoder preserves the numeric value and distinguishes integers from floating-point values where the wire type distinguishes them

#### Scenario: Unsupported value type is rejected
- **WHEN** a widget carries a `value` that is not a supported scalar (for example a map, list, or nil)
- **THEN** encoding reports an explicit error instead of silently omitting the property

#### Scenario: Patch updates a typed value
- **WHEN** a patch changes `value` from a string to a boolean or from one number to another
- **THEN** the patch field mask includes tag 25, the decoder updates the retained typed value, and the native renderer reflects the new value

### Requirement: Malformed typed value properties are rejected safely
Decoders SHALL validate the property tag 25 type marker, payload length, UTF-8 validity, and finite numeric encoding before mutating retained state. A malformed typed value SHALL produce a structured decode error and leave the previously retained tree and properties unchanged.

#### Scenario: Unknown value type marker
- **WHEN** a full-tree or patch payload contains tag 25 with an unknown scalar type marker
- **THEN** decoding returns a structured error and does not panic or substitute a default value

#### Scenario: Truncated or invalid numeric value
- **WHEN** a tag 25 payload is shorter than its declared scalar type or encodes a non-finite float
- **THEN** decoding returns a structured error

#### Scenario: Failed patch does not corrupt retained value
- **WHEN** a patch frame containing a malformed tag 25 value fails partway through decoding
- **THEN** the previously retained typed value and tree remain intact

### Requirement: Golden vectors and parity checks cover typed widget values
Canonical protocol vectors SHALL exercise tag 25 for each supported scalar type in full-tree and patch payloads, all implementations SHALL decode them identically, and protocol parity checks SHALL detect divergent type markers, tag definitions, or documentation.

#### Scenario: Typed value vectors decode identically
- **WHEN** the canonical vectors containing string, boolean, integer, and float tag 25 values are decoded by Elixir, Rust, Android, and iOS
- **THEN** every implementation reports the same node values and types

#### Scenario: Patch vector preserves value type
- **WHEN** a patch vector updates tag 25
- **THEN** every implementation applies the updated scalar with the same type and value

#### Scenario: Value type table drift is detected
- **WHEN** the canonical tag 25 scalar type marker mapping changes in one implementation but not the others
- **THEN** the protocol parity check fails and identifies the divergent value type

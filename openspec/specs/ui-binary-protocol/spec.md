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

# UI Binary Protocol Specification

## Purpose

Define a single, versioned binary wire contract for transferring Dala UI trees and incremental patches from Elixir to Rust and native iOS/Android renderers, with strict validation and cross-language parity.

## Requirements

### Requirement: One canonical protocol definition
The protocol header, version, opcodes, node-kind IDs, property tags, and numeric encodings SHALL be defined once and shared by the Elixir encoder, Rust decoder, and native iOS/Android decoders so all implementations agree byte for byte.

#### Scenario: Golden vectors decode identically
- **WHEN** canonical protocol vectors are decoded by the Elixir encoder/decoder, Rust crate, and native platforms
- **THEN** all implementations produce the same node kinds, properties, and tree structure

#### Scenario: Table drift is detected
- **WHEN** a node kind or property tag is added or renumbered in one implementation but not the others
- **THEN** the protocol parity check fails with the divergent identifier

#### Scenario: Documentation matches the wire format
- **WHEN** the protocol guide is compared against the encoder and decoder behavior
- **THEN** headers, opcodes, tags, and size fields described in the guide match the implemented format

### Requirement: Full-tree encoding is complete and self-consistent
A full-tree payload SHALL carry the declared node count, every node's identity, kind, layout hash, properties, and child links, and decoding SHALL retain the entire tree rather than only the root.

#### Scenario: Deep and wide trees round-trip
- **WHEN** a tree with multiple nesting levels and many siblings is encoded and decoded
- **THEN** every node is present with the correct parent/child relationships, kind, layout hash, and properties

#### Scenario: Tapped encoding preserves count and handlers
- **WHEN** a tree with nested nodes and multiple tap/change handlers is encoded through the tapped render path
- **THEN** the declared node count equals the actual node count and every handler appears in the tap list

#### Scenario: All catalog kinds are supported
- **WHEN** a node uses any component kind from the UI catalog
- **THEN** encoding and decoding preserve that kind without falling back to another node type

### Requirement: Property encoding is self-delimiting
Each encoded property SHALL identify its tag and length or fixed width so a decoder can skip an unknown tag without losing stream alignment, and every supported catalog property SHALL have a canonical encoding.

#### Scenario: Unknown property tag is skipped
- **WHEN** a decoder encounters a property tag it does not recognize
- **THEN** it skips the value using the encoded length or width and continues decoding the remaining properties

#### Scenario: Extended component properties round-trip
- **WHEN** nodes carry labels, options, URLs, placeholders, booleans, indices, JSON lists, and event handles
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
Field-mask bits SHALL correspond to the canonical property tag registry, and changes to properties outside the legacy subset SHALL be represented without being silently dropped.

#### Scenario: Patch changes extended properties
- **WHEN** a diff changes a property such as options, label, placeholder, disabled state, or an event handler
- **THEN** the encoded patch targets the correct property and the decoder applies it to the retained node

#### Scenario: Patch mask and payload agree
- **WHEN** a decoder reads a field-masked patch
- **THEN** the fields present in the payload match the mask bits and no bytes are misread as another field

### Requirement: Decoding is bounds-safe and transactional
Decoders SHALL validate lengths, counts, and offsets before reading, return a structured error for truncated or malformed payloads, and leave the retained tree unchanged when a frame fails validation.

#### Scenario: Truncated payload
- **WHEN** a full-tree or patch payload is truncated at any byte boundary
- **THEN** decoding returns an error instead of panicking or reading out of bounds

#### Scenario: Failed patch frame does not corrupt state
- **WHEN** a patch frame fails partway through decoding
- **THEN** the previously retained tree remains intact and the caller receives an error

#### Scenario: Unsupported protocol version
- **WHEN** a payload declares a protocol version the decoder does not support
- **THEN** decoding returns an explicit version error

### Requirement: Render dispatch applies the protocol end to end
The renderer SHALL send a full tree for initial or empty-tree renders, send patches only when a valid retained tree exists, forward applied updates to the native platform, and fall back to a full render when the platform cannot apply patches.

#### Scenario: Initial render of a screen
- **WHEN** a screen renders with no previously retained tree
- **THEN** the renderer sends a full-tree payload rather than a patch against a missing root

#### Scenario: Incremental update reaches the platform
- **WHEN** a subsequent render produces patches and the platform supports patch application
- **THEN** the platform receives the patch frame and the Rust retained tree matches the patched UI state

#### Scenario: Platform lacks patch support
- **WHEN** the active native platform does not implement patch application
- **THEN** the renderer falls back to sending a full tree and the UI updates correctly

#### Scenario: Platform reports patch failure
- **WHEN** the platform rejects or fails to apply a patch frame
- **THEN** the renderer falls back to a full-tree render and reports the failure through the documented error path

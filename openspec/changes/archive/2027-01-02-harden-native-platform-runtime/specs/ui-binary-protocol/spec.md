# Spec Delta

## ADDED Requirements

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

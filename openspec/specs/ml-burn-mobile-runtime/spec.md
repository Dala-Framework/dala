# ml-burn-mobile-runtime Specification

## Purpose

Provide Dala applications with mobile runtime visibility and memory-conscious serving defaults for the ExBurn/Burn backend on iOS and Android.

## Requirements

### Requirement: Mobile runtime diagnostics
The system SHALL provide an ExBurn mobile diagnostics operation that reports runtime platform, architecture, mobile status, resolved target, NIF load status, NIF source/path/error details when available, device information when the NIF is loaded, precision/storage capabilities, and recommended mobile serving options. The operation SHALL return a diagnostics result without raising when the NIF is unavailable or the target cannot be resolved.

#### Scenario: Diagnostics on a mobile runtime
- **WHEN** a caller requests ExBurn mobile diagnostics on an iOS or Android runtime
- **THEN** the result identifies the runtime as mobile and includes platform, architecture, target, NIF status, capabilities, and recommended mobile serving options

#### Scenario: Diagnostics when NIF is unavailable
- **WHEN** a caller requests ExBurn mobile diagnostics and the ExBurn NIF is not loaded
- **THEN** the result reports the NIF as unavailable with any available load error/source/path details and does not raise

#### Scenario: Diagnostics with invalid target override
- **WHEN** a caller requests ExBurn mobile diagnostics and a configured target override is invalid
- **THEN** the result includes a target resolution error and still returns the remaining diagnostic fields without raising

### Requirement: Mobile platform and target inspection
The system SHALL expose ExBurn mobile platform, architecture, mobile-status, and target-triple inspection operations for Dala callers. Platform/architecture/mobile-status inspection SHALL return a safe value for unrecognized runtimes, and target-triple resolution SHALL return a structured error when an override is invalid or the runtime target cannot be resolved.

#### Scenario: Inspect a recognized mobile target
- **WHEN** a caller inspects platform, architecture, mobile status, or target triple on a recognized iOS or Android runtime
- **THEN** the system reports the corresponding mobile platform/architecture and a canonical target triple

#### Scenario: Inspect an unrecognized runtime
- **WHEN** a caller inspects platform, architecture, or mobile status on an unrecognized runtime
- **THEN** the system returns a non-mobile/unknown classification and does not raise

#### Scenario: Invalid target override
- **WHEN** a caller resolves the target triple with an invalid configured override
- **THEN** the system returns a structured error describing the invalid target and does not raise

### Requirement: Mobile serving defaults
The system SHALL allow Dala Burn serving creation to opt into mobile memory-conscious defaults. When mobile defaults are requested, serving creation SHALL use a smaller batch size, single partition, no padding, and a mobile-appropriate batch timeout unless the caller explicitly supplies those options.

#### Scenario: Mobile defaults applied
- **WHEN** a caller builds a Burn serving with mobile defaults enabled and does not specify batch size, timeout, partitions, or padding
- **THEN** the serving uses mobile memory-conscious defaults for those options

#### Scenario: Explicit options override mobile defaults
- **WHEN** a caller builds a Burn serving with mobile defaults enabled and also specifies batch size, timeout, partitions, or padding
- **THEN** the explicitly supplied options take precedence over the mobile defaults

#### Scenario: Default behavior preserved
- **WHEN** a caller builds a Burn serving without requesting mobile defaults
- **THEN** the serving uses the existing non-mobile default behavior

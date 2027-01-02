# Embedded BEAM Runtime Startup Specification

## Purpose

Defines the embedded BEAM launch contract for iOS and Android so native hosts build valid startup arguments and environments, validate runtime paths and bridge state, start the BEAM at most once, and report actionable diagnostics instead of panicking or silently stalling.

## Requirements


### Requirement: Embedded BEAM launch arguments are well-formed
The native launcher SHALL pass a null-terminated argument vector to the BEAM with an argument count matching exactly the supplied arguments plus the executable name, containing no empty sentinel argument counted in `argc` and no embedded NUL bytes. Runtime-selected flags and overrides SHALL be appended without corrupting the vector.

#### Scenario: Normal embedded launch
- **WHEN** the app starts the embedded BEAM on iOS or Android
- **THEN** the argument vector passed to the runtime is null-terminated and `argc` equals the number of real arguments, with no extra empty argument counted

#### Scenario: Runtime flag override
- **WHEN** runtime flag overrides are present alongside default scheduler flags
- **THEN** the overrides are included in the launch arguments in order and the vector remains valid and null-terminated

#### Scenario: Argument contains invalid null byte
- **WHEN** a startup argument or path contains an embedded NUL byte or cannot be represented as a native string
- **THEN** startup fails with a diagnostic naming the invalid argument instead of panicking or passing a truncated value

### Requirement: Runtime paths and environment are validated before start
The launcher SHALL resolve the OTP runtime root, ERTS bin directory, application beams directory, and required library/include paths before starting the BEAM, SHALL verify each required path exists, and SHALL only use a documented fallback when its target path is valid. Environment variables exposed to the runtime MUST match the resolved paths.

#### Scenario: Valid runtime layout
- **WHEN** the app starts with a complete OTP runtime and application beams directory
- **THEN** the launcher sets the runtime environment to those resolved paths and starts the BEAM

#### Scenario: Missing required runtime path
- **WHEN** the ERTS bin directory, OTP root, or application beams directory is missing and no valid fallback exists
- **THEN** startup fails before entering the runtime with an actionable error naming the missing path

#### Scenario: Database/documents beams fallback
- **WHEN** the primary application beams directory is absent but a valid fallback beams directory exists
- **THEN** the launcher uses the validated fallback path and records it for diagnostics

#### Scenario: Android host storage unavailable
- **WHEN** the Android files directory or runtime extraction directory has not been initialized or is not writable
- **THEN** startup fails with a structured diagnostic instead of dereferencing a missing path or panicking

### Requirement: Native bridge initialization failures are explicit and recoverable
Native host bridge initialization SHALL validate the Java VM, activity/application context, files directory, and bridge class before use, SHALL return an explicit failure on invalid inputs or JNI exceptions, and SHALL leave no partially initialized global state that causes later calls to crash.

#### Scenario: Bridge initialized without valid host context
- **WHEN** bridge initialization is called before the activity/context or Java VM is available
- **THEN** initialization reports failure and subsequent service or launch calls do not crash or dereference null

#### Scenario: JNI exception during initialization
- **WHEN** a bridge class lookup or context call raises a JNI exception
- **THEN** the exception is cleared and reported as an initialization failure, and the VM remains usable

#### Scenario: Repeated bridge initialization
- **WHEN** bridge initialization is invoked more than once
- **THEN** it is idempotent or updates the stored context safely without duplicating registrations or leaking references

### Requirement: Embedded BEAM startup is single-shot and idempotent
The embedded BEAM SHALL be started at most once per process; concurrent or repeated startup requests MUST be serialized so a second launch cannot race, spawn a duplicate BEAM, or corrupt startup state.

#### Scenario: Repeated start request
- **WHEN** the host requests embedded BEAM startup after it has already started
- **THEN** the request completes as an idempotent already-started result without launching another BEAM

#### Scenario: Concurrent start requests
- **WHEN** two threads request embedded BEAM startup at the same time
- **THEN** only one runtime start occurs and both callers observe a consistent outcome

### Requirement: Android runtime preparation preserves runtime files
Android runtime preparation SHALL create or update only the intended runtime symlink entries, SHALL NOT delete unrelated regular files in the runtime bin directory, SHALL be safe to repeat, and SHALL report filesystem failures as startup errors.

#### Scenario: Symlink setup on extracted runtime
- **WHEN** runtime preparation runs against an extracted OTP bin directory
- **THEN** required executable aliases point to the intended runtime binaries and existing unrelated files remain intact

#### Scenario: Repeated runtime preparation
- **WHEN** runtime preparation runs again on an already prepared directory
- **THEN** the operation is idempotent and succeeds without removing required runtime files

#### Scenario: Symlink creation fails
- **WHEN** a required alias cannot be created because of permissions or a conflicting directory
- **THEN** preparation reports an actionable failure and startup does not proceed with a broken runtime layout

### Requirement: Startup progress and failures are observable
The launcher and bridge SHALL publish startup phase transitions and terminal failures so the host UI and diagnostics can distinguish progress from a stalled startup, and every startup failure path MUST leave an observable error message.

#### Scenario: Successful startup milestones
- **WHEN** the embedded BEAM starts successfully
- **THEN** startup phases advance through runtime preparation, bridge initialization, and runtime start to a terminal ready state

#### Scenario: Startup fails before runtime entry
- **WHEN** any startup prerequisite or native bridge initialization fails
- **THEN** the startup phase records the failing stage and an error message identifying the cause, and the app does not remain indefinitely in a loading state

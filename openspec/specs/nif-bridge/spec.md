# NIF Bridge Specification

## Purpose

Define the contract between Dala's Elixir runtime and its Rust NIF crate so every declared native function is actually reachable, safely executed, and verifiable in automated tests.

## Requirements

### Requirement: Declared NIFs match exported NIFs
Every native function declared in the Elixir NIF module SHALL have a Rust NIF export with the same name and arity for each target platform where it is declared, except platform-conditional functions that intentionally return `:not_supported` on other platforms.

#### Scenario: Declarations and exports are in sync
- **WHEN** the NIF contract check runs against the Elixir declarations and Rust exports
- **THEN** every declared function resolves to an exported NIF or an explicitly documented platform fallback

#### Scenario: Drift is detected before runtime
- **WHEN** a NIF is added to Elixir without a matching Rust export, or a Rust export is removed or renamed
- **THEN** the contract check fails with the missing or mismatched function name

#### Scenario: Public API calls reach the implementation
- **WHEN** a feature that declares a NIF on a target platform is invoked from its public Elixir API
- **THEN** the call executes the Rust implementation rather than raising `:nif_not_loaded`

### Requirement: Platform-host fallbacks are deterministic
When the NIF crate is not loaded or a capability is unavailable on the current platform, bridge functions SHALL return the documented fallback value or `:not_supported` instead of an unexpected `:nif_not_loaded` error, unless the caller explicitly requests a native-only operation.

#### Scenario: Unsupported ML backend on host platform
- **WHEN** a CoreML or ONNX operation is invoked on a platform where the backend is unavailable
- **THEN** the call returns `:not_supported` or the documented empty value

#### Scenario: Missing implementation is not hidden on device
- **WHEN** a declared NIF has no implementation on iOS or Android
- **THEN** the contract check fails instead of deferring the failure to a user interaction

### Requirement: Native callbacks and shared state are memory-safe
Bridge state and native-originated callback delivery SHALL NOT retain BEAM term or environment pointers after the originating NIF call returns, and concurrent NIF calls SHALL not corrupt bridge state or crash the VM.

#### Scenario: Native event arrives after NIF returns
- **WHEN** a native callback fires on a platform thread after the NIF call that registered it has returned
- **THEN** the event is delivered to the registered BEAM process without dereferencing stale term pointers

#### Scenario: Concurrent bridge calls
- **WHEN** multiple BEAM processes call rendering or stateful NIFs concurrently
- **THEN** calls complete with consistent results and the VM remains alive

### Requirement: Blocking bridge work is scheduler-safe
NIFs that parse large binaries or call into native UI/platform APIs SHALL run on dirty schedulers so normal BEAM schedulers remain responsive, and SHALL NOT hold shared locks across native callbacks that can re-enter the bridge.

#### Scenario: Large render payload does not starve schedulers
- **WHEN** a large UI tree or patch frame is decoded and dispatched to the platform
- **THEN** unrelated BEAM processes continue to run without scheduler starvation

#### Scenario: Native re-entry does not deadlock
- **WHEN** a native platform call synchronously triggers a bridge callback or another NIF
- **THEN** the call completes without deadlocking on the retained-tree lock

### Requirement: Fallible bridge functions use structured results
Fallible bridge functions SHALL return their documented success value (`:ok` or `{:ok, value}`) on success and `{:error, reason}` on protocol or native-operation failure, and SHALL NOT return an ambiguous bare `:error` atom or raise for malformed input.

#### Scenario: Malformed binary input
- **WHEN** a protocol NIF receives truncated or invalid binary data
- **THEN** it returns `{:error, reason}` with a descriptive reason and does not crash the VM

#### Scenario: Existing success contracts remain stable
- **WHEN** a previously successful NIF call is repeated with valid input
- **THEN** its documented success return value is unchanged

### Requirement: Bridge artifacts and tests are maintained
The repository SHALL NOT contain leftover patch or backup files for NIF sources, and all Rust bridge and protocol tests SHALL be compiled and executed by the project's test workflow.

#### Scenario: Repository hygiene check
- **WHEN** the working tree is inspected during validation
- **THEN** no `.bak`, `.orig`, or `.rej` NIF source artifacts are present

#### Scenario: Rust tests run in validation
- **WHEN** the project test workflow runs
- **THEN** the Rust protocol and bridge edge-case tests are compiled and executed, and failures fail the workflow

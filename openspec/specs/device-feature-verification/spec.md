# Device Feature Verification Specification

## Purpose

Define how Dala features are systematically verified on real device runtimes — iOS simulator and Android emulator — with recorded evidence, explicit unsupported-platform handling, and fixes plus regression tests for discovered defects.

## Requirements

### Requirement: Documented device verification matrix
The project SHALL maintain a device verification matrix listing each Dala feature area, its applicability on iOS simulator and Android emulator, how it is exercised, and its latest verified result.

#### Scenario: Matrix covers documented feature areas
- **WHEN** a developer consults the verification matrix
- **THEN** it lists the framework feature areas in priority order, including build/deploy/BEAM boot, protocol v4 rendering, UI components, navigation/events, dev tooling, storage/setup/platform APIs, message bus/plugins, and hardware/media/ML areas

#### Scenario: Platform applicability is explicit
- **WHEN** a feature cannot be exercised on a simulator or emulator because required hardware or OS capability is unavailable
- **THEN** the matrix marks it unsupported for that target with the reason and does not count it as a passing verification

### Requirement: End-to-end device verification evidence
Each applicable feature SHALL be verified on a running BEAM-backed Dala app on the iOS simulator and Android emulator, and the result SHALL be recorded with target, app/build identity, exercise steps, observed outcome, and evidence links.

#### Scenario: Feature verified as passing
- **WHEN** a feature is exercised on a target device according to the matrix
- **THEN** the matrix records a pass with the observed BEAM state or interaction result, device/build identity, and supporting evidence such as logs, test output, or screenshots where visual behavior matters

#### Scenario: Feature fails verification
- **WHEN** a feature's observed behavior contradicts its documented contract during a device run
- **THEN** the matrix records a fail with reproduction steps, expected versus actual behavior, and collected evidence before any fix is applied

#### Scenario: Runtime unavailable capability
- **WHEN** a feature is exercised on a target where its native capability is unavailable
- **THEN** verification confirms the documented unsupported or fallback behavior without crashing the app or silently succeeding

### Requirement: Fixes resolve defects in the owning repository
A defect found by device verification SHALL be fixed in the repository that owns the failing behavior, and the fix SHALL be re-verified on every target where the failure was observed.

#### Scenario: Defect fixed and re-verified
- **WHEN** a failure is attributed to runtime/native code, build/deploy tooling, or generated project templates
- **THEN** the fix is made in that owning repository, the affected native artifacts are rebuilt when needed, and the failing feature is re-run and recorded as passing on each previously failing target

#### Scenario: Fix preserves the feature contract
- **WHEN** a fix changes runtime, native, or template behavior to pass device verification
- **THEN** the documented feature contract is satisfied and no other verified feature regresses on the checked targets

### Requirement: Automated regression coverage for device-found defects
Every defect fixed as a result of device verification SHALL receive automated regression coverage that exercises the defect's root cause without requiring a physical device.

#### Scenario: Regression test fails before the fix
- **WHEN** the automated regression test for a device-found defect is run against the unfixed behavior
- **THEN** it fails and demonstrates the defect, and it passes after the fix

#### Scenario: Native-only defect coverage
- **WHEN** the defect is in native decoding, encoding, or bridge behavior
- **THEN** the regression coverage uses the applicable native/host harness or shared protocol vectors rather than relying only on manual device inspection

### Requirement: Repeatable verification runbook
A documented runbook SHALL describe the environment prerequisites, build/deploy commands, per-feature exercise and pass criteria, and result-recording format for repeating device verification.

#### Scenario: Another developer repeats verification
- **WHEN** another developer follows the runbook with a booted iOS simulator and Android emulator
- **THEN** they can build and deploy the verification app, run the listed feature checks, and update the verification matrix with the same result fields

### Requirement: Host test suites execute native bridge, renderer, manager, and launcher logic
The project test workflow SHALL compile and execute host-side tests for native runtime code without requiring a physical device, covering Android JVM-side bridge/helper/model/protocol logic, iOS Objective-C/Swift node parsing, view-model/renderer logic and platform-manager logic where host APIs permit, and embedded launcher argument/path/state logic. Each native runtime defect fixed by a change SHALL have a host regression test that fails before the fix and passes after it.

#### Scenario: Android host regression suite
- **WHEN** the Android host tests run
- **THEN** they execute tests for protocol typed values, Compose model/renderer prop mapping, WiFi JSON/scan handling, Bluetooth scan/GATT state transitions, motion scheduling, NFC payload parsing, and safe malformed-input handling, failing the workflow on any failure

#### Scenario: iOS host regression suite
- **WHEN** the iOS host tests run
- **THEN** they run protocol/node tests for typed values and equality/change detection, NDEF parsing and cancellation behavior, platform callback payload construction, and launcher argument/environment validation, failing the workflow on any failure

#### Scenario: Launcher contract tests
- **WHEN** embedded launcher tests run on the host
- **THEN** they assert argv null termination and exact argc, missing-path and fallback handling, idempotent/serialized startup, symlink preparation preserving regular files, and explicit bridge-initialization failures

#### Scenario: Regression test demonstrates the defect
- **WHEN** a regression test for a fixed native defect is run against the pre-fix implementation
- **THEN** it fails in a way that identifies the defective behavior, and it passes with the fix applied

### Requirement: Native host compile checks fail on correctness warnings
The repository's native host compile/typecheck commands SHALL treat compiler warnings in the native UI, platform-manager, and launcher sources as errors, or explicitly fail on warnings that indicate correctness defects such as duplicate protocol conformances, non-exhaustive switches, unreachable type casts, or ignored/unused results. The checked sources SHALL compile cleanly under those settings.

#### Scenario: Swift correctness warning
- **WHEN** an iOS Swift source under host verification introduces a duplicate conformance, a non-exhaustive node-kind switch, or another warning treated as an error
- **THEN** the iOS host verification command fails and reports the offending source and diagnostic

#### Scenario: Objective-C nullability and format warning
- **WHEN** an iOS Objective-C manager or node source passes nullable values to non-null APIs or uses invalid format/JSON construction that produces a compiler warning
- **THEN** the iOS host verification command fails instead of passing with warnings

#### Scenario: Native build verification remains repeatable
- **WHEN** a developer runs the documented Android and iOS host verification commands on a clean checkout
- **THEN** all native host tests and compile checks run without requiring device-only SDKs or hardware and report success or the exact failing test/diagnostic

# Spec Delta

## ADDED Requirements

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

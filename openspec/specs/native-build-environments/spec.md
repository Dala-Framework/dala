# native-build-environments Specification

## Purpose

Defines target-aware native build behavior so tooling, generated projects, and build scripts produce the correct artifacts for Android emulator/device and iOS simulator/device environments.

## Requirements

### Requirement: Native builds accept a canonical build environment selector
Native build entry points SHALL accept a selector for exactly one of `android-emulator`, `android-device`, `ios-simulator`, or `ios-device`, and SHALL build only the native targets, ABIs, and architectures required by that environment. Invalid or unsupported selectors MUST fail before compilation with an error naming the rejected value and supported selectors. Manual script invocation without a selector SHALL preserve the existing all-supported-target behavior for that platform.

#### Scenario: Android emulator environment builds only emulator ABIs
- **WHEN** a build is requested for `android-emulator`
- **THEN** only native artifacts required by the emulator ABI set are built and device-only ABIs are not compiled

#### Scenario: iOS device environment builds only device artifacts
- **WHEN** a build is requested for `ios-device`
- **THEN** only the arm64 iOS device native target is compiled and no simulator targets are built

#### Scenario: Invalid environment selector fails clearly
- **WHEN** a build is requested with an unknown environment selector
- **THEN** the build fails before compiling and names the rejected selector and the supported environment values

#### Scenario: Manual script without selector keeps all-target behavior
- **WHEN** a developer invokes a platform native build script directly without an environment selector
- **THEN** the script builds all targets that platform script supports today

### Requirement: iOS builds resolve matching target architecture and runtime
iOS native builds SHALL compile and link for the selected Apple target architecture (arm64 device; host-compatible arm64 or x86_64 simulator) and SHALL use OTP headers and libraries matching that architecture and target. Missing artifacts for the selected target MUST fail before linking with an actionable error naming the target and missing path.

#### Scenario: Apple Silicon simulator uses arm64 target and runtime paths
- **WHEN** an `ios-simulator` build runs on an Apple Silicon host
- **THEN** compilation and linking target the arm64 iOS simulator architecture and use the matching arm64 simulator OTP headers and libraries

#### Scenario: Intel simulator uses x86_64 target and runtime paths
- **WHEN** an `ios-simulator` build runs on an Intel host or with explicit x86_64 simulator selection
- **THEN** compilation and linking target the x86_64 iOS simulator architecture and use the matching x86_64 simulator OTP headers and libraries

#### Scenario: iOS device build uses device target and runtime
- **WHEN** an `ios-device` build runs
- **THEN** compilation and linking target arm64 iOS device with the device OTP runtime and device SDK

#### Scenario: Missing selected iOS artifact fails before linking
- **WHEN** a required iOS native static library for the selected target architecture is missing
- **THEN** the build fails before linking with an error naming the target architecture and expected artifact path

### Requirement: Android builds support device and emulator ABI selection
Android native builds SHALL support selecting device ABIs (`arm64-v8a`, `armeabi-v7a`) and emulator ABIs (`x86_64`, `x86`), and SHALL compile only the selected ABIs. Each selected ABI MUST use its matching Rust target, NDK linker, and ABI-specific OTP runtime inputs while preserving 16 KB ELF alignment. Missing toolchain, linker, or OTP runtime inputs for a selected ABI MUST fail before compilation or linking with an actionable error naming the ABI and prerequisite.

#### Scenario: Android emulator x86_64 builds only x86_64 artifacts
- **WHEN** an Android build selects the `x86_64` emulator ABI
- **THEN** only x86_64 native artifacts are built using the x86_64 Rust target, NDK linker, and x86_64 OTP runtime, with 16 KB alignment applied

#### Scenario: Android device arm64 build does not require arm32 or emulator inputs
- **WHEN** an Android build selects only `arm64-v8a`
- **THEN** the build succeeds without requiring armeabi-v7a, x86_64, or x86 toolchains or OTP runtimes

#### Scenario: Missing Android ABI prerequisite fails actionably
- **WHEN** the NDK linker or OTP runtime required for a selected Android ABI is unavailable
- **THEN** the build fails before compilation or linking with an error naming the ABI and the missing prerequisite

### Requirement: Android NDK discovery supports installed versions and host toolchains
Android native builds SHALL locate the NDK using configured NDK environment variables or the configured Android SDK's installed NDK versions, and SHALL locate the NDK host toolchain for the running host. Builds MUST NOT require a hardcoded NDK version path when a usable NDK is discoverable from configured environment or SDK locations.

#### Scenario: Installed NDK outside the hardcoded version is used
- **WHEN** the Android SDK contains a usable NDK version other than the historically hardcoded version and no NDK environment override is set
- **THEN** the build discovers and uses that installed NDK

#### Scenario: Explicit NDK environment override is honored
- **WHEN** an Android NDK environment variable points to a usable NDK directory
- **THEN** the build uses that NDK instead of SDK discovery

#### Scenario: No usable NDK found
- **WHEN** no usable NDK can be found from environment variables or the configured Android SDK
- **THEN** the build fails with an error naming the searched configuration inputs and how to provide a usable NDK

### Requirement: Generated iOS build scripts resolve simulator or device target
Generated iOS project build scripts SHALL resolve the selected environment (`ios-simulator` or `ios-device`) and MUST NOT hardcode a single simulator architecture. Simulator builds SHALL use the host-compatible architecture with matching OTP paths; device builds SHALL target arm64 iOS device with device SDK and OTP inputs.

#### Scenario: Generated iOS simulator build matches host architecture
- **WHEN** a generated iOS project is built for the simulator on Apple Silicon or Intel
- **THEN** the generated build uses the host-compatible simulator architecture, Swift/Clang target triple, and matching simulator OTP paths

#### Scenario: Generated iOS physical-device flow targets device
- **WHEN** a generated iOS project build is run for a physical device
- **THEN** the generated build targets arm64 iOS device with device SDK and device OTP inputs

### Requirement: Generated Android build configuration supports selectable ABIs
Generated Android project build scripts/templates SHALL accept a selected ABI list covering device and emulator ABIs, apply ABI filters for only those ABIs, and supply ABI-specific OTP inputs without requiring unselected ABIs.

#### Scenario: Generated Android emulator build selects x86_64 without arm dependencies
- **WHEN** a generated Android project is built for a `x86_64` emulator target
- **THEN** its ABI filters include x86_64, its native build receives x86_64 OTP inputs, and it does not require arm64 or arm32 OTP inputs

### Requirement: Orchestrated native builds provision only selected environment artifacts
Native build, prebuild, and deploy orchestration SHALL resolve the build environment from explicit target/device selection or the connected device, prebuild only the native artifacts required for that environment, and require only the OTP runtime targets and toolchain inputs needed by that environment. It MUST report structured actionable diagnostics when a selected environment's runtime or toolchain is unavailable and MUST NOT silently fall back to a different ABI or architecture.

#### Scenario: Emulator build does not fail for unselected device OTP
- **WHEN** an Android build is orchestrated for an emulator environment and the device-only arm32 OTP runtime is missing
- **THEN** the orchestration prebuilds and requires only the emulator ABI artifacts and OTP runtime needed by that environment

#### Scenario: Connected device type selects environment
- **WHEN** native build orchestration targets a connected Android emulator, Android device, iOS simulator, or iOS device
- **THEN** the resolved build environment matches that device type and only that environment's native artifacts and OTP runtime are required

#### Scenario: Missing runtime for selected environment is diagnosed
- **WHEN** the OTP runtime matching the selected environment's architecture or ABI is unavailable
- **THEN** the orchestration reports a structured error naming the environment, required ABI or architecture, and remediation, without using an unrelated ABI or architecture

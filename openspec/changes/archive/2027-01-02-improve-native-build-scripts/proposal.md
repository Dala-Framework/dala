# Proposal

## Why

Native build entry points in `dala`, `dala_dev`, and `dala_new` are hardcoded to one device family or build every target unconditionally: Android scripts build all ABIs and orchestration always provisions both arm64 and arm32 OTP runtimes, Android emulator ABIs are missing from generated projects, and iOS simulator scripts assume arm64 while physical-device builds live in a separate generated flow. Building for Android emulator, Android device, iOS simulator, or iOS device therefore compiles unnecessary targets, requires unrelated toolchains/runtimes, or silently targets the wrong architecture.

## What Changes

- Define a canonical build-environment contract (`android-emulator`, `android-device`, `ios-simulator`, `ios-device`) used consistently by in-repo native scripts, generated project scripts/templates, and `dala_dev` build orchestration.
- Make `dala`'s iOS and Android Rust build/helper scripts target-aware: accept explicit target/ABI or environment selectors, build only requested artifacts, resolve host architecture and Android NDK/toolchain locations, verify expected outputs, preserve 16 KB ELF alignment, and fail with actionable errors for unknown selectors or missing prerequisites. Manual invocation without a selector preserves the existing all-target behavior.
- Update generated iOS build scripts/templates (native and LiveView) and physical-device script generation to resolve simulator vs device target, choose the host-appropriate simulator architecture and matching OTP include/library paths, and link only the selected target's artifacts instead of hardcoding arm64 simulator assumptions.
- Update generated Android Gradle/CMake templates and in-repo example build files to support environment-selected ABI filters including emulator `x86_64`, map each selected ABI to its Rust target, NDK linker, and ABI-specific OTP runtime inputs, and avoid requiring unselected ABIs.
- Update `dala_dev` build, prebuild, and native deploy orchestration to select the environment from an explicit target or the device type/connected device, prebuild and package only the selected ABIs/targets, provision only the OTP runtimes required by that selection, and report structured actionable diagnostics when a selected ABI/target runtime or toolchain is unavailable.
- Add regression coverage for script target selection, generated build configuration, and orchestration target/ABI selection.

## Capabilities

### New Capabilities

- `native-build-environments`: target-aware native build behavior for Android emulator/device and iOS simulator/device environments, covering canonical selection, host/architecture/toolchain resolution, selected-artifact builds, generated project build scripts, and actionable failure diagnostics.

### Modified Capabilities

- `android-native-build`: Android native builds support selected ABI sets including emulator `x86_64`, map ABI-specific OTP/toolchain inputs, and do not require building or provisioning unselected device ABIs.

## Impact

- `dala`: `ios/rust/build_ios.sh`, `ios/xcode_build_rust.sh`, `ios/prepare_rust.sh`, `android/jni/rust/build_android.sh`, example native build files, and OpenSpec specs/tests.
- `dala_dev`: `DalaDev.NativeBuild`, `DalaDev.NativeBuild.AndroidRust`, `DalaDev.Build.Targets`, `DalaDev.Build.Ios.Script`, `DalaDev.Prebuild`, `Mix.Tasks.Dala.{Build,Deploy,Prebuild}`, and related tests.
- `dala_new`: iOS build script template/shared steps, LiveView build script generation, and Android Gradle/CMake project templates.
- Existing build commands and raw scripts keep their current defaults when no selector is given. OTP runtime tarball cross-compilation/publishing for new ABIs is unchanged; a missing runtime for a selected environment produces an actionable diagnostic before compilation/linking instead of silently using an unrelated ABI.

# Proposal

## Why

Generated Dala Android projects can fail to build with a Gradle/CMake error (`libdala_beam.a` missing for `aarch64-linux-android`) even though CMake configure completes, blocking `mix dala.deploy`/Gradle builds for users on standard OpenJDK + Android SDK setups. The Android template and example also emit noisy Android SDK toolchain warnings and lack clear OpenJDK/SDK compatibility guidance, making setup failures hard to diagnose.

## What Changes

- Make the Android native build path for generated projects and the Android verify example reliably produce the required Rust static libraries (`libdala_nif.a`, `libdala_beam.a`) for the selected ABI, or fail with actionable diagnostics that identify the missing toolchain prerequisite (Rust target, NDK, cargo, linker).
- Align the generated Android CMake/Gradle template with the verified example build settings needed for Android device compatibility (including 16KB page-size Rust link flags) and keep template/example build plumbing consistent.
- Improve OpenJDK/Android SDK/NDK toolchain compatibility for generated Android projects: document/surface supported JDK and Android toolchain expectations and reduce avoidable SDK package/XML warning noise where practical.
- Update stale generated build comments/config that no longer match the static-library CMake linking model.

## Capabilities

### New Capabilities
- `android-native-build`: Reliable, diagnosable Android native build/toolchain behavior for Dala-generated projects and examples, including Rust cross-compilation, OpenJDK/Android SDK compatibility expectations, and actionable failure reporting.

### Modified Capabilities
<!-- None. No existing spec requirement changes identified; this adds coverage for Android native build behavior not currently specified. -->

## Impact

- Affected code (expected): `dala_new/priv/templates/dala.new/android/app/src/main/jni/CMakeLists.txt.eex`, `dala_new/priv/templates/dala.new/android/app/build.gradle.eex`, `dala_new/priv/templates/dala.new/android/build.gradle.eex`, `dala_new/priv/templates/dala.new/android/gradle.properties.eex` (as needed), and `examples/verify_app/android/app/src/main/jni/CMakeLists.txt` / related Android example build files.
- Affected tooling/docs: Android build/setup guidance in `dala` and/or `dala_dev` (doctor/deploy diagnostics) may need updates so OpenJDK/SDK/NDK prerequisites are explicit.
- Cross-repo coordination: template fixes live in `dala_new`; runtime/example parity and any build diagnostics may touch `dala` and `dala_dev` (per AGENTS multi-repo rule).
- No runtime UI/API behavior changes; no wire/protocol changes.

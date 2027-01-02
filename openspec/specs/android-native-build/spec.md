# android-native-build Specification

## Purpose

Defines reliable, diagnosable Android native build behavior for Dala-generated projects and examples across supported Java/Android toolchains.

## Requirements

### Requirement: Android native build produces required ABI artifacts
The Android native build for a Dala project SHALL produce the native artifacts required to link the app for each Android ABI selected for the build environment, covering device ABIs (`arm64-v8a`, `armeabi-v7a`) and emulator ABIs (`x86_64`, `x86`), and SHALL require only those selected ABIs. If a required Dala native artifact for a selected ABI is unavailable, the build SHALL fail before linking with a clear error that names the missing artifact and the selected target ABI.

#### Scenario: Required native artifact is built
- **WHEN** a user builds a generated Dala Android project for a selected ABI with required Rust and Android NDK prerequisites installed
- **THEN** the build completes the native link step without a missing Dala native-library error for that ABI

#### Scenario: Required native artifact is missing
- **WHEN** a required Dala native artifact for the selected ABI is unavailable at link time
- **THEN** the build fails with an actionable error that identifies the missing artifact and the ABI being built

#### Scenario: Emulator ABI is selected
- **WHEN** a user builds a generated Dala Android project for the `x86_64` emulator ABI
- **THEN** the native build uses x86_64 Rust and NDK inputs with 16 KB alignment and does not require arm64 or arm32 native artifacts or OTP runtimes

#### Scenario: Unselected ABIs are not required
- **WHEN** a user builds a generated Dala Android project for only `arm64-v8a`
- **THEN** the build does not fail because armeabi-v7a, x86_64, or x86 native artifacts or OTP runtimes are absent

### Requirement: Android native build reports actionable toolchain prerequisites
When Android native build prerequisites are missing or incompatible, the build or project diagnostics SHALL report which prerequisite failed (Java/JDK, Android SDK/NDK, Rust toolchain, or Android Rust target) and a next step to fix it.

#### Scenario: Rust Android target is missing
- **WHEN** a user builds a generated Dala Android project without the required Rust Android compilation target installed
- **THEN** the build or diagnostic output names the missing Rust target and provides a concrete install/fix action

#### Scenario: NDK or cargo prerequisite is unavailable
- **WHEN** a user builds a generated Dala Android project without a usable cargo executable or required Android NDK toolchain
- **THEN** the build or diagnostic output names the unavailable prerequisite and fails before producing an ambiguous link error

### Requirement: Generated Android projects support documented OpenJDK toolchains
Generated Dala Android projects SHALL document and support a defined set of OpenJDK LTS versions for Android Gradle builds, and SHALL fail with an actionable message when an unsupported Java runtime is used.

#### Scenario: Supported OpenJDK is used
- **WHEN** a user builds a generated Dala Android project with a documented supported OpenJDK version
- **THEN** the Gradle build evaluates project configuration without a Java-toolchain incompatibility caused by Dala project templates

#### Scenario: Unsupported Java runtime is used
- **WHEN** a user builds a generated Dala Android project with an unsupported Java runtime version
- **THEN** the build or project guidance provides an actionable message identifying the unsupported Java version and a supported OpenJDK version to use

### Requirement: Dala-produced Android native artifacts are 16 KB page-size compatible
The Android native build for a Dala project SHALL produce native shared libraries whose ELF LOAD segments are aligned to at least 16 KB (16384 bytes) for each configured Android ABI, so the packaged app satisfies Android 16 KB page-size compatibility requirements. All in-repo Android native build entry points that build or link Dala-produced Android native shared libraries (including generated-project templates, in-repo example Android projects, and legacy/reference build files kept in this repo) SHALL apply both 16 KB ELF alignment link arguments (`max-page-size=16384` and `common-page-size=16384`). When a Rust target is cross-compiled as part of such a build, the Rust link configuration SHALL also include both 16 KB page-size link arguments.

#### Scenario: Built JNI library is 16 KB aligned
- **WHEN** a user builds a generated Dala Android project for a configured ABI
- **THEN** each Dala-produced native shared library for that ABI has ELF LOAD segment alignment of at least 16 KB

#### Scenario: Alignment is enforced by the build configuration
- **WHEN** a Dala Android native build is run with supported toolchain prerequisites
- **THEN** the build configuration applies 16 KB ELF alignment without relying on ambient environment variables being set by the user

#### Scenario: In-repo example Android native build is 16 KB aligned
- **WHEN** a developer builds an in-repo Dala Android example project for a configured ABI
- **THEN** each Dala-produced native shared library produced by that example build has ELF LOAD segment alignment of at least 16 KB

#### Scenario: Legacy reference build entry point enforces 16 KB alignment
- **WHEN** a developer uses an in-repo legacy/reference Android native build entry point that links a Dala-produced shared library
- **THEN** that build entry point applies both required 16 KB ELF alignment link arguments to the linked shared library

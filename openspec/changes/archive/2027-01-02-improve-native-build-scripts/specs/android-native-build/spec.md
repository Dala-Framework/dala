# Spec Delta

## MODIFIED Requirements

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

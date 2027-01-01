# Proposal

## Why

Android App Compatibility checks report that some native libraries in a Dala-built Android app are not 16 KB ELF-aligned. The existing `android-native-build` requirement already mandates 16 KB alignment for Dala-produced Android native artifacts, but in-repo Android native build entry points still have gaps (the legacy `android/jni/Android.mk` documents the flag without applying it, and the in-repo example CMake passes an incomplete Rust 16 KB RUSTFLAGS set). This change closes those repo-owned gaps so every Android native artifact built by this repository's own build paths is 16 KB compatible.

## What Changes

- Fix `android/jni/Android.mk` (legacy/reference ndk-build path) to actually apply 16 KB ELF link flags to the final shared library, not only document them.
- Fix `examples/verify_app/android/app/src/main/jni/CMakeLists.txt` to pass both required 16 KB Rust link arguments (`max-page-size=16384` and `common-page-size=16384`) consistently for Android Rust staticlib builds.
- Add repo-owned Android target cargo linker configuration for in-repo Rust crates that are built for Android (`android/jni/rust`, and Android-target config where applicable for `native/dala_nif`, `native/dala_onnx`, `native/dala_gpu`) so 16 KB alignment does not depend on ambient environment variables.
- Audit in-repo Android native build scripts/entry points for missing 16 KB alignment flags and align them with the existing 16 KB policy.
- Document out-of-scope reported libraries that are not built by this repo (OTP runtime binaries from OTP release tarballs; third-party Android dependencies such as CameraX/ML Kit) so the compatibility report is mapped to ownership.

## Capabilities

### New Capabilities

<!-- None. -->

### Modified Capabilities
- `android-native-build`: Clarify that 16 KB ELF alignment applies to all in-repo Android native build entry points and Dala-produced Android native artifacts (including legacy/reference build files and in-repo example Android projects), and that Rust/C/C++ link configuration must include both required 16 KB page-size link arguments.

## Impact

- Affected code: `android/jni/Android.mk`, `android/jni/rust/build_android.sh` (verification only; already aligned), `android/jni/rust/.cargo/config.toml` (if added), `native/dala_nif/.cargo/config.toml` (if added), `native/dala_onnx/.cargo/config.toml` (if added), `native/dala_gpu/.cargo/config.toml` (if added), `examples/verify_app/android/app/src/main/jni/CMakeLists.txt`.
- Affected systems: Android native build/link for Dala JNI bridge and in-repo Android example apps; Android cross-compiled Rust crates owned by this repo.
- Out of scope (not built by this repo): `libinet_gethost.so`, `liberl_child_setup.so`, `libepmd.so` (OTP runtime distribution / dala_dev+OTP release pipeline), `libsurface_util_jni.so`, `libimage_processing_util_jni.so` (CameraX), `libbarhopper_v3.so` (ML Kit), `libhello2.so` (not found in this repo). These require fixes in their owning build/release pipelines.
- No public Elixir API changes.

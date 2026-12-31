# Proposal

## Why

Android warns (and Android 15+ 16KB-page devices/environments require) that apps ship 16 KB ELF-aligned native libraries. A real-device install of a Dala-based Android app reports six non-compliant `.so` files: the OTP runtime binaries `liberl_child_setup.so`, `libepmd.so`, and `libinet_gethost.so` (LOAD segment alignment 0x1000, verified in `test_proj/kkk/android/app/src/main/jniLibs/arm64-v8a/`), plus third-party binaries `libbarhopper_v3.so`, `libimage_processing_util_jni.so` (ML Kit barcode scanning), and `libverifyapp.so`. The OTP binaries come from Dala's published Android OTP runtime tarballs, so Dala's build/release pipeline must produce 16 KB-compatible artifacts.

## What Changes

- Make Dala-produced Android native binaries 16 KB ELF-aligned: ensure the Android Rust build path (`android/jni/rust/build_android.sh` / CMake-driven cargo builds) passes `-Wl,-z,max-page-size=16384` (and common-page-size) reproducibly, not only when an ambient RUSTFLAGS happened to be set.
- Make Android OTP runtime tarballs ship 16 KB-aligned native binaries (`.so`) for arm64 and arm32 by updating the OTP Android cross-build/release process (dala_dev release scripts/build config) to link with 16 KB page alignment.
- Update the Dala Android app template (dala_new) to keep the final JNI link 16 KB-aligned (already present) and to pin third-party native deps that ship 16 KB-aligned binaries where applicable (notably ML Kit barcode scanning / CameraX), so newly generated apps do not reintroduce known-incompatible third-party `.so`s.
- Add a verification step/check that inspects produced/packaged Android `.so` ELF LOAD alignment and fails or reports when a Dala-owned binary is below 16 KB.
- Document the third-party `libverifyapp.so` case as an external/debug-environment binary to confirm (not built or shipped by Dala) and record the ownership split (dala / dala_dev / dala_new / consumer deps).

## Capabilities

### New Capabilities
<!-- None. This change extends existing Android build/release compatibility requirements. -->

### Modified Capabilities
- `android-native-build`: Add a requirement that Dala-produced Android native artifacts are 16 KB-page-size compatible (ELF LOAD segments aligned to >= 16 KB) for each configured ABI, and that the build makes the alignment flag explicit/reproducible.
- `otp-runtime-distribution`: Add a requirement that published Android OTP runtime tarballs contain 16 KB-page-size compatible native shared libraries for the supported Android targets.

## Impact

- Affected code (this repo): `android/jni/rust/build_android.sh`, `android/jni/Android.mk` (legacy path consistency), Android build docs/guidance as needed, and any build/CI verification script for ELF alignment.
- Cross-repo (required by AGENTS rule 5): `dala_dev` OTP Android cross-build/release scripts (`scripts/release/tarball_android_arm*.sh` packaging path and the upstream OTP Android build flags/NDK toolchain used to produce the tarballs) must produce 16 KB-aligned OTP `.so`s; `dala_new` templates (`priv/templates/dala.new/android/...`) must keep 16 KB link flags and update third-party dep versions that ship incompatible native libs.
- Third-party dependencies (consumer/template): `com.google.mlkit:barcode-scanning:17.2.0` and CameraX 1.3.4 are the source of `libbarhopper_v3.so` / `libimage_processing_util_jni.so` in generated test apps; versions must be evaluated/updated to 16 KB-compatible releases. `libverifyapp.so` origin is unconfirmed (likely external/debug verification) and must be identified before claiming a fix.
- APIs: no Elixir runtime API change. Build/release artifact compatibility contract changes.
- Systems: Android NDK linker flags (`-Wl,-z,max-page-size=16384`), Rust cargo linker args for Android targets, OTP cross-compilation for Android, Google Play / Android 16 KB page size device compatibility.

# Tasks

## 1. Dala Android build scripts (this repo)

- [x] 1.1 Update `android/jni/rust/build_android.sh` to set 16 KB Android linker flags explicitly for all Android cargo builds (e.g. `RUSTFLAGS` including `-C link-arg=-Wl,-z,max-page-size=16384`), and verify by running the script's build path for at least one Android target and confirming the produced `.so`/linked artifacts report PT_LOAD alignment >= 16384.
- [x] 1.2 Make the legacy `android/jni/Android.mk` path consistent with the actual Rust crate output and 16 KB alignment expectations (document or adjust), and verify the referenced artifact names/flags match `android/jni/rust/Cargo.toml` and the 16 KB requirement.
- [x] 1.3 Add a reproducible ELF 16 KB alignment check (script or documented command) that scans Android `.so` files and fails when any Dala-owned library has PT_LOAD align < 16384; verify it reports pass/fail on a known-aligned and known-misaligned sample.

## 2. Dala_new Android template (cross-repo, coordinate)

- [x] 2.1 Confirm `dala_new/priv/templates/dala.new/android/app/src/main/jni/CMakeLists.txt.eex` keeps 16 KB link flags for the final JNI lib and RUSTFLAGS for Rust cargo builds; add/adjust only if a path is missing, and verify by generating/inspecting a template build config for 16 KB flags.
- [x] 2.2 Update ML Kit / CameraX dependency versions in `dala_new/priv/templates/dala.new/android/app/build.gradle.eex` to minimum versions verified to ship 16 KB-aligned native libs for arm64-v8a/armeabi-v7a, and verify by inspecting the resolved AAR/native `.so` alignments or vendor release evidence.
- [x] 2.3 Regenerate/update affected test apps (e.g. `test_proj/kkk`, `test_proj/second_app`) to pick up template changes, and verify their Android build configs no longer pin the known-incompatible versions.

## 3. Dala_dev OTP Android runtime (cross-repo, coordinate)

- [ ] 3.1 Identify the exact OTP Android cross-build configuration in `dala_dev` that produces `liberl_child_setup.so`, `libepmd.so`, `libinet_gethost.so` (and other packaged Android `.so`s) and add 16 KB linker flags; verify by rebuilding one Android target and checking PT_LOAD alignment >= 16384 for those libs.
- [ ] 3.2 Rebuild Android arm64 and arm32 OTP runtime tarballs, run the ELF alignment check over every packaged `.so`, and verify no packaged Android runtime `.so` is below 16 KB.
- [ ] 3.3 Publish updated OTP runtime tarballs per the canonical release workflow and verify public download URLs resolve (per `otp-runtime-distribution` spec).

## 4. Verification and closure

- [ ] 4.1 Install a rebuilt Dala Android debug app on a 16 KB-compatible Android environment/device and verify the Android compatibility warning no longer lists Dala-owned OTP libs (`liberl_child_setup.so`, `libepmd.so`, `libinet_gethost.so`) or Dala-built libs.
- [ ] 4.2 Confirm the origin of `libverifyapp.so`; if it is external (Play/debug verification) document it as outside Dala-owned scope, otherwise fix/upgrade the source and verify it no longer appears as non-16KB.
- [x] 4.3 Verify ML Kit third-party libs (`libbarhopper_v3.so`, `libimage_processing_util_jni.so`) are 16 KB-aligned after dependency update, or record the blocking upstream dependency with evidence.

## Workflow follow-up

- Archive the change after the cross-repo fixes are merged/released and verification is recorded.
- Verify the archived result and update `android-native-build` / `otp-runtime-distribution` main specs as part of archive.

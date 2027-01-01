# Tasks

## 1. Repo Android native build entry points

- [x] 1.1 Update `android/jni/Android.mk` to apply 16 KB ELF alignment link flags (`-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384`) on the final linked/shared-library module path it documents, and verify the file contains the actual flags (not only a comment).
- [x] 1.2 Update `examples/verify_app/android/app/src/main/jni/CMakeLists.txt` so `DALA_RUSTFLAGS` includes both 16 KB link arguments (`max-page-size=16384` and `common-page-size=16384`) consistent with `target_link_options`, and verify the CMake file shows both arguments in both places.

## 2. Rust Android cross-compilation defaults

- [x] 2.1 Add Android-target-scoped 16 KB `rustflags` config for in-repo Rust Android build entries that lack it (at minimum `android/jni/rust/.cargo/config.toml`; add `native/dala_nif/.cargo/config.toml`, `native/dala_onnx/.cargo/config.toml`, and/or `native/dala_gpu/.cargo/config.toml` only where those crates are Android-cross-compiled as shared/native artifacts), scoped to Android target triples without hardcoding NDK linker paths, and verify the config files parse as TOML and contain both 16 KB link-arg values.
- [x] 2.2 Confirm `android/jni/rust/build_android.sh` still exports both 16 KB link arguments and keeps the NDK linker resolution working; verify by running `bash -n android/jni/rust/build_android.sh` and a dry/readability check of the emitted flag values.

## 3. Verification and scope record

- [x] 3.1 Build the in-repo Android native artifacts that are practical in CI/local env (at minimum the `android/jni/rust` Android target build or the example app native build path used by this repo) and verify produced shared libraries (`.so`) report ELF LOAD segment alignment `0x4000` via `llvm-readelf -l`/`readelf -l`; record the command/output in the change notes or PR description.
- [x] 3.2 Record ownership for the reported non-aligned libs: confirm OTP libs (`libinet_gethost.so`, `liberl_child_setup.so`, `libepmd.so`) are outside this repo (OTP runtime/dala_dev pipeline), third-party libs (CameraX/ML Kit) are external, and `libhello2.so` is not produced by this repo; verify by linking the evidence (file search / build ownership) in the implementation PR or change notes.

## Workflow follow-up

- Archive the change after the code changes and verification evidence are reviewed.
- Verify the archived result.

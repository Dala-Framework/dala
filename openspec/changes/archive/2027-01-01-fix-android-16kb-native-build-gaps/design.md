# Design

## Context

See `proposal.md` for motivation. The `android-native-build` spec already requires Dala-produced Android native shared libraries to have ELF LOAD segment alignment >= 16 KB and requires build configuration to apply it without ambient env vars. This repo owns several Android native build entry points: `android/jni/rust/build_android.sh` (Rust staticlib build), `android/jni/Android.mk` (legacy/reference ndk-build), and in-repo example CMake builds (e.g. `examples/verify_app/android/app/src/main/jni/CMakeLists.txt`). It also owns Rust crate sources cross-compiled for Android (`native/dala_nif`, `native/dala_onnx`, `native/dala_gpu`, `android/jni/rust`).

Reported non-aligned libs map to ownership as follows (analysis only; no code change outside this repo):
- `libinet_gethost.so`, `liberl_child_setup.so`, `libepmd.so` — OTP runtime binaries packaged from OTP release tarballs; owned by OTP/dala_dev release pipeline (`otp-runtime-distribution` spec), out of scope for this repo.
- `libsurface_util_jni.so`, `libimage_processing_util_jni.so` — AndroidX CameraX third-party binaries.
- `libbarhopper_v3.so` — ML Kit third-party binary.
- `libhello2.so` — not present in this repo source/build outputs; ownership unknown.

## Goals / Non-Goals

**Goals:**
- Make every in-repo Android native build entry point in this repo apply 16 KB ELF alignment (`max-page-size=16384` and `common-page-size=16384`) when producing/linking Android shared libraries.
- Make in-repo Rust Android cross-compilation carry 16 KB link args by default at the crate/build-entry-point level, without requiring ambient RUSTFLAGS.
- Keep the fix scoped to this repo and consistent with the existing `android-native-build` spec.

**Non-Goals:**
- Fixing OTP runtime tarball binaries or dala_dev/OTP release scripts (different repo/pipeline).
- Fixing third-party AAR/shared-library dependencies (CameraX, ML Kit).
- Changing public Elixir APIs or runtime behavior.
- Reworking the canonical generated-project CMake template in `dala_new` (different repo).

## Decisions

### 1. Fix legacy/reference Android.mk to apply flags, not just comment them
`android/jni/Android.mk` currently contains a comment telling users to add 16 KB LDFLAGS but does not set them. Add `LOCAL_LDFLAGS += -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384` in the shared-library link path (or the module section that produces/links the final shared lib) so the reference build entry point enforces the requirement.

*Alternative considered:* Delete Android.mk. Rejected because it is explicitly kept as a legacy/reference path and the change should be minimal.

### 2. Make example CMake RUSTFLAGS include both 16 KB arguments
`examples/verify_app/android/app/src/main/jni/CMakeLists.txt` sets `DALA_RUSTFLAGS` to only `-C link-arg=-Wl,-z,max-page-size=16384` but its final `target_link_options` already includes both max/common page-size. Add `common-page-size=16384` to `DALA_RUSTFLAGS` for consistency and to ensure any Rust-produced linked artifact in that build path carries both arguments.

*Alternative considered:* Leave as-is because final shared lib already has both link options. Rejected because the requirement states build configuration applies 16 KB alignment and the inconsistency is an avoidable gap.

### 3. Add target-scoped Cargo config for Android Rust crates
Add `.cargo/config.toml` (or equivalent target-scoped rustflags) for Android targets in in-repo Rust crates/build dirs that may be cross-compiled for Android (`android/jni/rust`, `native/dala_nif`, `native/dala_onnx`, `native/dala_gpu` as applicable). Scope to Android target triples only; set only `rustflags` link-args, not linker paths.

Rationale: `build_android.sh` and dala_dev pass RUSTFLAGS in some flows, but env RUSTFLAGS overrides Cargo config rustflags. Target-scoped config provides a repo-owned default when env is absent while not breaking existing env-driven builds.

*Alternatives considered:*
- Rely only on dala_dev/build scripts: rejected because this repo's source should be safe by default when built directly.
- Set global RUSTFLAGS in config: rejected because it would affect non-Android targets.

### 4. Verify with ELF inspection
Verification should use `llvm-readelf -l` or `readelf -l` on produced Android shared libraries and confirm LOAD segment alignment is `0x4000` (16384). Static archives (`.a`) are not the compliance artifact; final shared libs are.

## Risks / Trade-offs

- [Cargo `rustflags` in config is overridden by env RUSTFLAGS] → Keep build scripts/dala_dev passing both flags; config is a defensive default, not the only path.
- [Android target config may be added to a crate that is never built for Android in practice] → Scope only to Android target triples and only 16 KB link args; no host-target impact.
- [Legacy Android.mk structure may not produce a shared lib in the same module form expected] → Inspect the file during apply and place `LOCAL_LDFLAGS` on the actual final shared-library module; keep change minimal.
- [Reported OTP/third-party libs remain non-compliant] → Explicitly document out-of-scope ownership in proposal/tasks; do not claim fixed by this repo.

## Migration Plan

- Land the repo build-config fixes.
- For local verification, build affected Android native artifacts and inspect ELF LOAD alignment (`0x4000`) for produced `.so` files.
- Rollback is a straightforward revert of build config changes; no data/runtime migration.

## Open Questions

- None that change scope or approach. The exact set of native crates that produce Android `.so` artifacts in real app packaging should be confirmed during apply by checking build paths that consume them (staticlib vs cdylib), but this does not change the 16 KB alignment requirement.

# Design

## Context

See `proposal.md` (Why). A real-device Android 16 KB compatibility warning names six non-aligned `.so` files. Verified locally (`test_proj/kkk/android/app/src/main/jniLibs/arm64-v8a/`): `liberl_child_setup.so`, `libepmd.so`, `libinet_gethost.so` have ELF PT_LOAD alignment 0x1000 (4 KB). These come from the Android OTP runtime tarballs built/released by `dala_dev`.

Current Dala-side Android build state (verified):
- `dala_new` template `android/app/src/main/jni/CMakeLists.txt.eex` already sets final JNI shared-lib link options `-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384` and passes `RUSTFLAGS=-C link-arg=-Wl,-z,max-page-size=16384` to the `cargo build` invocations for `dala_nif` and `dala_beam`. This covers newly generated apps' Dala-built libs.
- `android/jni/rust/build_android.sh` (legacy/manual Rust Android build path in this repo) builds release targets but does not set 16 KB linker flags; no `.cargo/config` is present. Past target fingerprints show the flag was used in at least one build, but it is not reproducible from the script.
- `android/jni/Android.mk` is a legacy path that references `libdala_beam.so` as a prebuilt shared library while `android/jni/rust/Cargo.toml` builds `staticlib` (`libdala_beam.a`). It is inconsistent with the modern CMake template path.
- Generated/test apps pin `com.google.mlkit:barcode-scanning:17.2.0` and CameraX `1.3.4`; these are the source of the reported ML Kit native libs.
- `libverifyapp.so` is reported as "Unknown error" and has no source in this repo or the test app's declared deps; origin must be confirmed.

Constraint: this repo owns runtime code/templates/docs; OTP tarball builds live in `dala_dev`; project templates live in `dala_new` (AGENTS rule 5).

## Goals / Non-Goals

**Goals:**
- Make Dala-owned Android native binaries (Dala-built JNI/Rust libs and published OTP runtime `.so`s) 16 KB ELF-aligned for supported Android ABIs.
- Make the 16 KB alignment explicit and reproducible in build scripts/config (no ambient env dependency).
- Make generated Android projects keep 16 KB-safe Dala build settings and avoid known-incompatible pinned third-party native deps where a compatible version is identified.
- Provide a repeatable verification step that detects non-16KB Dala-owned `.so` artifacts.

**Non-Goals:**
- Rebuilding or patching third-party closed-source binaries we do not own (e.g. Google Play / ML Kit internals) beyond upgrading dependency versions.
- Guaranteeing `libverifyapp.so` is fixed without confirming its origin.
- Changing Elixir runtime APIs or UI behavior.
- Reworking the Android build system beyond what is needed for 16 KB compatibility.

## Decisions

### 1. Treat 16 KB alignment as a build-contract requirement for every Dala-owned Android ELF
- **Decision:** Every `.so` produced or packaged by Dala/Dala_dev for Android (OTP runtime libs, Dala JNI/Rust-produced libs) must have PT_LOAD `p_align >= 16384`.
- **Rationale:** The device warning evaluates each packaged `.so`; fixing only one source leaves the app non-compliant.
- **Alternative:** Fix only the OTP libs named in the warning. Rejected because other Dala-owned Android libs could fail the same check and the script/template paths would remain non-reproducible.

### 2. Enforce flags at the build invocation points (not global developer environment)
- **Decision:** Set max/common-page-size flags in the concrete build entry points.
  - CMake template (already present): keep `target_link_options(... -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384)` and `RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384"` for cargo invocations.
  - `android/jni/rust/build_android.sh`: export/set `RUSTFLAGS` (or per-target cargo rustflags) to include `-C link-arg=-Wl,-z,max-page-size=16384` for Android targets; keep existing NDK linker selection.
  - `dala_dev` OTP Android cross-build: pass 16 KB link flags through the NDK/OTP build configuration used to produce `erl_child_setup`, `epmd`, `inet_gethost` and other Android `.so`s packaged into tarballs (exact knob depends on the OTP build system used; implementer must confirm in dala_dev build scripts/env).
- **Rationale:** The template CMake path proves the flag works in this project; applying it at every entry point makes all supported build paths consistent.
- **Alternative:** Document "set RUSTFLAGS manually". Rejected (non-reproducible, easy to regress).

### 3. Fix OTP runtime binaries at the source (dala_dev) and republish
- **Decision:** Rebuild Android arm64/arm32 OTP runtime tarballs with 16 KB alignment and publish new pinned assets (per otp-runtime-distribution workflow), then update Dala/DalaDev references as needed.
- **Rationale:** The failing OTP `.so`s are prebuilt artifacts inside the tarball; consumers cannot relink them.
- **Alternative:** Post-process `.so`s with an ELF alignment tool. Rejected as brittle and harder to verify than a clean rebuild.

### 4. Handle third-party libs via dependency updates and documentation
- **Decision:** Update `dala_new` Android template deps (ML Kit barcode-scanning, CameraX) to versions verified to ship 16 KB-aligned native libs; record the evaluated versions in the change. For `libverifyapp.so`, identify origin during implementation; if external (Play/debug verification), document it as outside Dala-owned artifact scope.
- **Rationale:** We do not build these binaries; dependency updates are the supported fix.
- **Alternative:** Vendor/pin old binaries or strip them. Rejected.

### 5. Add an ELF alignment verification check
- **Decision:** Add a small verification script/check (Python or shell+readelf/llvm-readelf) that reads ELF PT_LOAD `p_align` for Android `.so` files and exits non-zero when any Dala-owned library is < 16384. Use it in release verification (OTP tarball publish flow) and as a local troubleshooting check.
- **Rationale:** The issue was detected by Android's check; an equivalent local check prevents regressions and validates rebuilt tarballs.
- **Alternative:** Rely on manual device install warnings only. Rejected (slow feedback, no CI guard).

## Risks / Trade-offs

- [NDK/toolchain variance in dala_dev OTP build] → Confirm the exact linker-flag mechanism used by the OTP Android cross-build (otp_build/configure/NDK clang) before editing; verify with the ELF check on produced `.so`s.
- [Third-party dep upgrades change behavior/API] → Limit upgrades to minimum versions that provide 16 KB-aligned libs; validate template app build/scanner flow.
- [`libverifyapp.so` origin unclear] → Treat as an investigation item in tasks; do not claim fixed unless reproduced/identified.
- [Legacy Android.mk/build_android.sh path may be unused] → Keep changes minimal and consistent; prefer CMake template path as canonical, but do not leave legacy scripts producing incompatible artifacts.
- [Older Android devices/toolchains] → 16 KB alignment is backward-compatible with 4 KB page devices; risk is low.

## Migration Plan

1. Land Dala-side script/template verification changes (this repo) and dala_new template dep/flag updates.
2. Update dala_dev OTP Android build flags, rebuild arm64/arm32 tarballs, run ELF alignment verification over tarball contents, publish per canonical release workflow.
3. Bump pinned OTP hash / update consumers if tarball hash changes; regenerate or update affected test apps.
4. Verify on a real Android 16 KB environment/device: install debug app and confirm the 16 KB compatibility warning no longer lists Dala-owned libs; confirm third-party libs are resolved or explicitly identified.

Rollback: revert template/script flag changes; for OTP tarballs, keep prior pinned hash available until new tarballs are verified.

## Open Questions

- What is the exact source of `libverifyapp.so` in the reported install (Play verification/debug packaging vs a dependency)? Implementation should confirm before closing that item.
- Which minimum ML Kit / CameraX versions ship 16 KB-aligned `libbarhopper_v3.so` and `libimage_processing_util_jni.so` for the app's ABI set? (Resolvable by checking release notes/artifact inspection during implementation; does not change the spec/approach.)

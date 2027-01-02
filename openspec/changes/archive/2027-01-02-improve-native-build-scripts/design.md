# Design

## Context

See `proposal.md` for motivation. The current build path spans three repositories and duplicates target assumptions at each layer:

- `dala`: raw Rust scripts build every target unconditionally (`ios/rust/build_ios.sh` builds all three Apple targets; `android/jni/rust/build_android.sh` builds all four Android ABIs, ignores unknown flags, and pins NDK `27.0.12077973`), plus Xcode helper scripts and in-repo example build files.
- `dala_dev`: `DalaDev.NativeBuild` always ensures arm64 and arm32 Android OTP/JNI libraries for debug/release builds, `DalaDev.Build.Targets` only narrows platforms by device, and the iOS physical-device script is generated separately from the simulator script. `DalaDev.OtpDownloader` supports `android-arm64`, `android-arm32`, `ios-sim` (arm64), and `ios-device`; `DalaDev.NativeBuild.AndroidRust` already maps `x86_64`/`x86` targets but defaults to device ABIs only.
- `dala_new`: `DalaNew.IosBuildSteps` and the iOS build script template hardcode arm64 simulator flags, include paths, and Swift target triples. The LiveView patcher duplicates these assumptions. Android `build.gradle.eex` filters only `arm64-v8a`/`armeabi-v7a`, and `CMakeLists.txt.eex` maps every non-armeabi ABI to arm64 OTP/Rust inputs.

Existing behaviors that must be preserved: manual script invocation defaults to all targets, 16 KB ELF alignment on Android Linux link steps, device build defaults (Android arm64+arm32, iOS arm64 device), structured `DalaDev.NativeBuild` results/diagnostics, and existing build/deploy CLI flags. The working tree already contains uncommitted changes in `dala_dev` (`AndroidRust`, iOS scripts, tests) that this work must extend rather than revert.

## Goals / Non-Goals

**Goals:**

- One canonical environment vocabulary shared by shell scripts, generated project scripts, and Elixir orchestration.
- Deterministic target/ABI/architecture resolution from explicit selection, host architecture, or connected device type.
- Build only selected artifacts, and validate the exact OTP/toolchain prerequisites for those artifacts before compilation/linking.
- Keep raw scripts usable standalone and keep existing defaults backwards compatible.

**Non-Goals:**

- Publishing new prebuilt OTP runtime tarballs for x86_64 Android emulator or Intel iOS simulator. This change selects/maps runtime inputs for those targets and fails actionably when an x86_64 runtime is not available; adding new cross-compiled release assets is a separate release task.
- Rewriting the iOS physical-device build/signing flow or unifying it into the simulator script. Both scripts become target-explicit and share the target-aware Rust builder.
- Changing Android release signing, deployment transport, or binary protocol behavior.

## Decisions

### 1. Canonical environment values and precedence

Use four canonical values everywhere: `android-emulator`, `android-device`, `ios-simulator`, `ios-device`. Elixir orchestration resolves them in one pure helper in `DalaDev.Build.Targets` (with injectable discovery/exec seams for tests) using precedence:

1. Explicit target option (`--target <environment>`) on `mix dala.build`, `mix dala.deploy`, and `mix dala.prebuild`.
2. Explicit `--device` id resolved against discovered Android/iOS devices (`Device.type` `:emulator`/`:physical`/`:simulator`).
3. When no explicit selection exists and connected devices for the selected platform are unambiguous, that device type's environment; mixed or empty device sets fall back to the existing platform defaults (`android-device` for Android, `ios-simulator` for iOS). Mixed connected environments require an explicit selection rather than guessing.

Downstream shell scripts receive `DALA_BUILD_ENV` plus resolved target details (`DALA_ANDROID_ABIS`, `DALA_IOS_SIM_ARCH`). Raw shell scripts parse the same `--env` value (and `--abi`/`--arch` overrides) so direct invocation uses identical names. Alternative considered: separate `--platform` + `--device-kind` flags; rejected because every script and template would need combinatorial parsing and cross-repo validation.

### 2. Environment-to-artifact mapping

- `android-device`: default ABI set `arm64-v8a,armeabi-v7a`, preserving release/device behavior; explicit `--abi`/`--abis` can narrow it.
- `android-emulator`: resolve the emulator ABI from the connected emulator's `ro.product.cpu.abi` when a device id is known, otherwise default from host architecture (`arm64-v8a` on arm64 hosts, `x86_64` on x86_64 hosts); explicit ABI override wins. Allow `x86_64` and `x86` in addition to arm ABIs.
- `ios-simulator`: architecture is `arm64` on Apple Silicon and `x86_64` on Intel, or explicit `arm64`/`x86_64`/`universal`; `universal` requires both builds and fails if either is missing (no silent single-arch fallback).
- `ios-device`: `aarch64-apple-ios`, device SDK and device OTP runtime only.

The environment resolver returns structured data (`environment`, `abis`/`arch`, `otp_targets`, script path) so build, prebuild, and deploy use the same selection instead of recomputing it independently. Alternative considered: infer inside each shell script; rejected because `dala_dev` still needs the same data to prebuild and provision OTP before invoking scripts.

### 3. Target-aware raw Rust scripts

`dala/ios/rust/build_ios.sh` becomes the single source for building the Rust static libraries for Apple targets:

- Accept `--env ios-simulator|ios-device` (or `--target simulator|device|all`) and `--arch auto|arm64|x86_64|universal`; no selector keeps the current build-all behavior.
- Install/build only required Rust targets, build both the launcher (`libdala_beam_ios.a`) and NIF (`libdala_nif.a`) with target-correct flags, verify output paths, and create universal simulator output only when both architectures were requested and exist.
- `ios/xcode_build_rust.sh` and `ios/prepare_rust.sh` become thin target-aware wrappers that select the target/arch and copy/lipo the produced libraries, dropping stale helper-library assumptions that current Dala no longer ships.

`dala/android/jni/rust/build_android.sh` gains:

- `--env` and repeatable/comma-separated `--abi` selection mapped through the existing ABI-to-Rust-target table; no selector keeps all four ABIs.
- Strict argument parsing so unknown options fail instead of being silently ignored; `--release` remains accepted for compatibility since release is the default build profile.
- NDK discovery order: `ANDROID_NDK_HOME`, `ANDROID_NDK_ROOT`, explicit SDK `ndk/<version>` directories (preferring a directory that actually has a usable host toolchain/linker, keeping the documented tested version first when present), then legacy `ANDROID_HOME/ndk/<version>`. Host prebuilt directory is chosen from available directories rather than assuming only `darwin-x86_64`/`linux-x86_64`.
- Existing 16 KB `RUSTFLAGS` and NDK linker resolution are reused per selected target; unknown ABI or missing linker fails naming the ABI and searched NDK paths.

### 4. Generated project scripts and templates

- `dala_new` Android Gradle: read an ABI list from an explicit Gradle property (`dala.android_abis`) or environment (`DALA_ANDROID_ABIS`), defaulting to `arm64-v8a,armeabi-v7a`, and feed it to `ndk.abiFilters`. Read ABI-specific OTP paths for arm64 (`dala.otp_release`), arm32 (`dala.otp_release_arm32`), and x86_64 (`dala.otp_release_x86_64` / `DALA_ANDROID_OTP_RELEASE_X86_64`), passing only the relevant CMake `-D` arguments.
- `dala_new` Android CMake: explicit branch per supported ABI with its OTP variable, Rust target, CMake target env suffix, and NDK clang linker (`aarch64-linux-android28-clang`, `armv7a-linux-androideabi28-clang`, `x86_64-linux-android28-clang`, `i686-linux-android28-clang`). Unknown ABI fails with `FATAL_ERROR`. Keep both 16 KB link arguments and existing actionable cargo/linker diagnostics. Host prebuilt detection checks available NDK host directories instead of assuming one.
- `dala_new` iOS: `DalaNew.IosBuildSteps` is parameterized by resolved simulator architecture so the template and LiveView-generated script share one implementation. `ios/build.sh.eex` resolves environment/arch from `DALA_BUILD_ENV`, `DALA_IOS_SIM_ARCH`, or `uname -m`, uses the matching `-arch`, Swift triple (`<arch>-apple-ios17.0-simulator`), OTP include directory (`include/<arch>-apple-iossimulator`), and verifies matching OTP headers exist before compiling. Rust static libraries are built through `$DALA_DIR/ios/rust/build_ios.sh --env ios-simulator --arch <arch>` rather than hardcoded `cargo ... --target aarch64-apple-ios-sim`.
- `dala_dev` generated physical script: set/validate `ios-device`, target arm64 device SDK, and invoke the same target-aware Rust builder for device artifacts. Signing and install logic stay unchanged.
- In-repo example native build files (`examples/verify_app/...`) follow the same ABI branch/host NDK resolution rules where they are reference build entry points.

### 5. Orchestration and prebuild changes

- Thread resolved environment and ABIs through `DalaDev.NativeBuild` (build/release/install), `DalaDev.Prebuild`, and `DalaDev.NativeBuild.AndroidRust`. `AndroidRust.required_abis/0` remains the device default; environment-based callers pass `abis: ...`.
- `ensure_jni_libs/3` runs only for selected ABIs, and Gradle receives `DALA_ANDROID_ABIS` plus ABI-specific OTP env vars. OTP helper packages/binaries remain 16 KB checked per selected ABI.
- `OtpDownloader` maps selected Android ABIs explicitly to targets; unknown/unsupported ABI must return an actionable error instead of falling through to arm64. For ABIs without a pinned prebuilt runtime, accept an explicit runtime path override (used for Gradle/OTP include inputs) or fail before Gradle with remediation. iOS simulator validates that the chosen OTP root contains the requested architecture's include directory, failing with a diagnostic when absent. Deploy-time OTP push maps `x86_64`/`x86` to the matching runtime directory instead of the arm64 default.
- `mix dala.build`, `mix dala.deploy`, and `mix dala.prebuild` add `--target <environment>` (and document it in help); prebuild keeps `--abis` as the explicit lowest-level override. Structured results include resolved environment/ABI/arch in diagnostic data so JSON consumers can see what was built.

## Risks / Trade-offs

- **Drift between shell scripts, Elixir, and templates** → Keep target resolution in one Elixir resolver and centralize iOS Rust build in `dala/ios/rust/build_ios.sh`; share simulator compile/link steps through `DalaNew.IosBuildSteps`; add rendered-template and script-argument tests.
- **Backwards compatibility** → Manual scripts with no selector and Gradle templates with no ABI env keep existing defaults; existing CLI commands and flags remain valid; `--release` remains accepted.
- **x86_64 runtime gaps** → Native scripts/templates can target x86_64, but until prebuilt OTP runtime targets exist, orchestration must fail early and actionably instead of silently using arm64; optional explicit runtime path override avoids hard-blocking local workflows.
- **NDK version/API differences** → Prefer explicit env override, then the documented version if present, then the newest NDK with a usable host toolchain; diagnostics list searched paths and versions; linker lookup retains versioned `<prefix><api>-clang` fallback.
- **Multi-device ambiguity** → Only unambiguous connected device sets auto-select; mixed connected device types require `--target`/`--device` to avoid building/installing wrong ABIs.
- **Existing uncommitted work** → Implementation tasks must extend current `dala_dev` changes (`AndroidRust` path handling, iOS script updates) without reverting them; run focused tests plus `mix format && mix credo --strict` in each touched repo.

## Migration Plan

1. Land raw script target selection and tests in `dala` (scripts keep all-target defaults).
2. Add environment resolver, prebuild/OTP/ABI plumbing, and CLI `--target` support in `dala_dev`; update existing tests and add emulator/simulator/device cases.
3. Update `dala_new` iOS shared steps/templates and Android Gradle/CMake templates plus LiveView generation, and align example build files.
4. Verify unit tests, rendered template checks, `bash -n` on scripts, and `mix format && mix credo --strict` across touched repos. Rollback is a normal revert of the change; no persisted state or data migration is involved.

# Design

## Context

Generated Dala Android projects (template in `dala_new/priv/templates/dala.new/android/...`, mirrored by `examples/verify_app/android/...`) build Rust static libs during CMake configure via `execute_process(cargo build ...)` and then link `libdala_beam.a` and `libdala_nif.a` into the app JNI library. The reported failure shows CMake configure succeeding but Ninja failing with a missing `libdala_beam.a` for `aarch64-linux-android`, which gives no actionable cause (missing Rust target, NDK/toolchain issue, cargo failure details, or path mismatch). The templates also lag the verify example on 16KB page-size flags and contain stale build comments. The user additionally requested OpenJDK support and reduced/confident handling of Android SDK toolchain warnings. See proposal.md (Why/What Changes) and `specs/android-native-build/spec.md`.

Constraints: Android builds run on macOS/Linux developer machines with system-installed OpenJDK, Android SDK/NDK, and Rust; Dala must not depend on `Mix` at runtime inside generated native build scripts; fixes must be coordinated across `dala_new` (template), `dala` (example/docs), and possibly `dala_dev` (doctor/diagnostics) per AGENTS.md.

## Goals / Non-Goals

**Goals:**
- Make Android native build failures actionable by surfacing the failing prerequisite/artifact and next step.
- Ensure generated template and verify example use consistent, ABI-aware Rust build/link settings for required Dala static libs.
- Define and support documented OpenJDK LTS versions for generated Android Gradle builds; detect/report unsupported Java runtimes clearly.
- Reduce avoidable Android SDK/Gradle warning noise where template/config changes are safe.

**Non-Goals:**
- Reworking the Dala runtime/native bridge architecture or the OTA/runtime packaging format.
- Fixing user-local Android SDK installation corruption (e.g. duplicate `platforms;android-37.0` directories) beyond actionable detection/guidance.
- Supporting every JDK/AGP/Gradle combination; only documented supported matrix is in scope.
- iOS build changes except where shared docs mention them.

## Decisions

### 1. Verify Rust build outputs explicitly after `execute_process`
- **Decision:** After each cargo build, check the expected `.a` exists at the resolved path and emit `FATAL_ERROR` with ABI, expected path, manifest, cargo executable, and captured command output when missing/failing.
- **Rationale:** The observed symptom is a late Ninja missing-file error after configure "success"; explicit verification turns it into an early, actionable configure error.
- **Alternatives:** Rely on cargo exit code only (insufficient - does not catch wrong-path/unexpected output location); move builds to a custom CMake target (cleaner dependency model, but larger template change and higher regression risk for generated projects).

### 2. Normalize cargo target/output configuration in template and example
- **Decision:** Use an explicit, consistent target-dir strategy for both `dala_nif` and `dala_beam` (or explicitly document/validate the default), and keep CMake's expected lib paths derived from the same variables. Add missing 16KB page-size `RUSTFLAGS` and link options to the generated template to match the verify example.
- **Rationale:** Path/flag drift between template and verify_app is a known source of generated-project regressions; consistent variables remove ambiguity about where artifacts land.
- **Alternatives:** Keep current mixed target-dir behavior (works when paths match, but brittle and hard to diagnose); always prebuild via external script only (would break existing CMake-driven flow).

### 3. Add toolchain preflight diagnostics
- **Decision:** Add clear checks/messages for missing `cargo`, missing Rust Android targets, missing/invalid NDK linker path, and unsupported Java runtime. Where practical, surface these in CMake configure and/or `mix dala.doctor`/deploy diagnostics; document the supported OpenJDK versions in generated project docs/templates.
- **Rationale:** Users hit environment issues (OpenJDK/SDK/NDK/Rust target) before Dala code; actionable diagnostics reduce setup churn.
- **Alternatives:** Only document prerequisites (low effort, but does not satisfy "actionable failure"); auto-install Rust targets/NDK components (too invasive/implicit).

### 4. Handle SDK warnings as compatibility guidance, not hard failure
- **Decision:** Treat Android SDK package.xml/version/location warnings as non-fatal warnings; document supported Android command-line tools/SDK layouts and avoid template pins that amplify noise. Only fail on conditions that prevent building (missing artifact/prerequisite/unsupported JDK for Gradle).
- **Rationale:** The reported SDK XML warnings did not cause the failure; hard-failing on them would create false negatives on partially functional SDK installs.
- **Alternatives:** Suppress all warnings (hides real issues); enforce strict SDK layout validation (breaks common local setups).

### 5. Cross-repo parity
- **Decision:** Apply the template fix in `dala_new`, mirror in `dala/examples/verify_app`, and update `dala_dev` doctor/deploy messaging if needed. Keep generated comments/config aligned with the staticlib model.
- **Rationale:** AGENTS.md requires batching multi-repo user-visible fixes to avoid ghost regressions.
- **Alternatives:** Fix only the test project locally (not durable).

## Risks / Trade-offs

- [CMake `execute_process` output is noisy/large] → Capture only on failure or tail the relevant error; keep success path quiet.
- [Gradle/AGP version bumps can break existing projects] → Prefer minimal compatible bump and/or explicit JDK support matrix; document migration in template README/comments.
- [Target-dir normalization may change artifact locations] → Derive all expected paths from one source of truth and verify files exist.
- [JDK detection differs across macOS/Linux/CI] → Use Gradle/Java properties already available in the build, with fallback guidance rather than brittle shell assumptions.
- [User-local SDK corruption causes warnings] → Report as guidance, not a Dala build failure.

## Migration Plan

- Update templates and example in lockstep; regenerate or patch existing generated projects by applying the same CMake/Gradle deltas.
- For users already on a broken generated project, rerun build after updating template files; if using an older generated CMakeLists, replace it with the fixed template output.
- Rollback is a plain file revert in template/example repos; no data migration.

## Open Questions

- Which OpenJDK LTS versions should be declared "supported" by default for current templates (17 only, or 17 and 21) given the pinned Gradle/AGP versions? (Resolve during apply by checking AGP/Gradle compatibility matrix and choosing the least risky matrix.)

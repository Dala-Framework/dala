# Tasks

## 1. Android CMake native-build diagnostics (template)

- [x] 1.1 In `dala_new/priv/templates/dala.new/android/app/src/main/jni/CMakeLists.txt.eex`, capture cargo build output and verify `DALA_NIF_LIB`/`DALA_BEAM_LIB` exist after each `execute_process`; fail with `FATAL_ERROR` that includes ABI, missing path, manifest, cargo executable, and build output. Verify by reading the template and confirming both build blocks report actionable failure paths and explicit file-exists checks.
- [x] 1.2 Normalize Rust build configuration in the same template: keep ABI/target/linker selection consistent, add 16KB page-size `RUSTFLAGS` (matching verify_app), and make target-dir/output-path expectations explicit for both `dala_nif` and `dala_beam`. Verify by diffing template against `examples/verify_app/android/app/src/main/jni/CMakeLists.txt` for required flags/paths.
- [x] 1.3 Add a template-level prerequisite check/message for missing Rust Android targets/NDK linker/cargo (actionable next step). Verify with a static review that the error text names the prerequisite and a fix command/action.

## 2. Android Gradle/OpenJDK/SDK compatibility (template)

- [x] 2.1 Update `dala_new/priv/templates/dala.new/android/app/build.gradle.eex` stale CMake comment to match the staticlib CMake model and add/adjust config comments for supported OpenJDK/Android toolchain expectations. Verify by inspecting the generated-template content for no stale `.so`-in-`jniLibs` claim.
- [x] 2.2 Define the supported OpenJDK LTS matrix for the pinned AGP/Gradle versions (template `android/build.gradle.eex`, Gradle wrapper settings) and make the template fail or warn with an actionable message for unsupported Java runtimes (or document the enforced check in build config). Verify by confirming the selected JDK matrix matches AGP/Gradle compatibility and the template contains the corresponding check/guidance.
- [x] 2.3 Address avoidable Android SDK warning noise where safe (e.g., document/align commandline-tools/AGP expectations; avoid template settings that trigger known benign warnings) without masking real build failures. Verify by documenting the warning classes (SDK XML v4/package.xml/duplicate platform location) and the chosen mitigation/guidance.

## 3. Example and cross-repo parity

- [x] 3.1 Apply the same CMake diagnostics/flags/path consistency fixes to `examples/verify_app/android/app/src/main/jni/CMakeLists.txt` (and any related verify_app Android build files) so example and template do not drift. Verify with a diff showing intentional parity for the shared build logic.
- [x] 3.2 Update `dala_new` template files in the `dala_new` repo to match the fixed Android build behavior (cross-repo, required by AGENTS.md). Verify by comparing `dala_new/priv/templates/dala.new/android/...` with the fixed example/template logic.
- [x] 3.3 If deploy/doctor surfaces Android build prerequisites, update `dala_dev` diagnostics/messages to report missing OpenJDK/Android SDK/NDK/Rust target prerequisites actionably (cross-repo). Verify by running the relevant `mix test`/unit coverage for touched diagnostics (or a focused scripted check) in `dala_dev`.

## 4. Integration verification

- [x] 4.1 Run `mix format` and relevant tests in touched repos (`dala`, `dala_new` template tests if present, `dala_dev` tests for diagnostics) and confirm they pass. Verify by capturing command outputs.
- [x] 4.2 Reproduce the original failure path on a generated Android project (or verify_app) with the fixed CMake/Gradle config: confirm missing-prerequisite cases emit actionable errors and a properly provisioned OpenJDK+Android SDK+NDK+Rust-target environment proceeds past the previous `libdala_beam.a` missing-link failure. Verify with command output/log evidence.

## Workflow follow-up

- When ready to implement, start the openspec-apply-change workflow for `fix-android-build-openjdk-sdk-compat`.
- Archive the change after the project's review requirements are satisfied.

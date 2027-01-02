# Verification notes

## 5.1 (tests/format/credo)

- `dala`: `bash scripts/test_native_build_scripts.sh` ✅ PASS. `mix test --failed` ❌ 7 pre-existing unrelated failures (`Dala.ScreenComponentCommunicationIntegrationTest`, `nil` encode tag 25) in dirty worktree. `mix format --check-formatted` ❌ only pre-existing unrelated files. `mix credo --strict` ❌ 123 pre-existing warnings.
- `dala_new`: `mix test` ✅ 286 passed, 0 failures. `mix credo --strict` ✅ no issues.
- `dala_dev`: `mix test` ✅ 2017 passed, 0 failed, 1 skipped, 10 excluded (after aligning test fixtures with new workspace-target lib paths / ABI getprop / healthy-project setup).

## 5.2 (generated project verification)

Commands:
- `cd /tmp && mix dala.new demo_app54` (installed/new `dala_new`)
- `bash -n /tmp/demo_app54/ios/build.sh` ✅
- static inspection of generated iOS/Android config
- `cd /tmp && mix dala.new demo_lv54 --liveview`
- static inspection of generated LiveView iOS build script

Outcomes:
- Generated native `ios/build.sh`: supports canonical env selection (`DALA_BUILD_ENV=ios-simulator|ios-device`, default simulator), host/explicit simulator arch (`DALA_IOS_SIM_ARCH=auto|arm64|x86_64`), maps to arm64/x86_64 simulator triples and `RUST_IOS_ENV`/target (`aarch64-apple-ios-sim` / `x86_64-apple-ios`), validates matching OTP include dir. `bash -n` passed.
- Generated LiveView `ios/build.sh`: same env/arch selection markers present.
- Generated Android `app/build.gradle`: supports `DALA_ANDROID_ABIS`/`dala.android_abis` (default `arm64-v8a,armeabi-v7a`), validates non-empty, passes per-ABI OTP vars including x86_64/x86.
- Generated Android `jni/CMakeLists.txt`: explicit ABI branches for `arm64-v8a`, `armeabi-v7a`, `x86_64`, `x86`; per-ABI OTP var/Rust target/NDK clang linker; unknown ABI `FATAL_ERROR`; 16 KB link/RUSTFLAGS preserved.

Environment coverage (config-level): `android-emulator` (select x86_64/x86 ABI), `android-device` (default arm64-v8a/armeabi-v7a), `ios-simulator` (host/explicit arm64 or x86_64), `ios-device` (arm64 device path).

## 5.3

Not run (no end-to-end emulator/simulator/device orchestration evidence captured in this session).

## 5.3 (end-to-end orchestration selection / diagnostics)

Commands (in `dala_dev`, `mix run`):
- `DalaDev.Build.Targets.native_envs()` / `supported_android_abis()`
- `DalaDev.Build.Targets.resolve_native_env(platform: :android, target: "android-device")`
- `resolve_native_env(platform: :android, target: "android-emulator")`
- `resolve_native_env(platform: :android, target: "android-emulator", android_abi: "x86_64")`
- `resolve_native_env(platform: :ios, target: "ios-simulator")`
- `resolve_native_env(platform: :ios, target: "ios-simulator", ios_sim_arch: "x86_64")`
- `resolve_native_env(platform: :ios, target: "ios-device")`
- invalid/conflict cases + `DalaDev.OtpDownloader.target_info("android-x86_64")`

Outcomes (selection only, no unselected ABI/runtime required):
- `android-device` => ABIs `["arm64-v8a","armeabi-v7a"]`, OTP targets `["android-arm64","android-arm32"]`, gradle env sets `DALA_ANDROID_ABIS=arm64-v8a,armeabi-v7a`.
- `android-emulator` (host default) => ABIs `["arm64-v8a"]` only, OTP target `["android-arm64"]` only.
- `android-emulator` + `android_abi=x86_64` => ABIs `["x86_64"]` only, OTP target `["android-x86_64"]` only (no arm32/arm64 required).
- `ios-simulator` => arch `arm64` (host), script env `DALA_BUILD_ENV=ios-simulator`, `DALA_IOS_SIM_ARCH=arm64`, OTP target `["ios-sim"]`.
- `ios-simulator` + `ios_sim_arch=x86_64` => arch `x86_64` only.
- `ios-device` => arch `arm64`, `DALA_BUILD_ENV=ios-device`, OTP target `["ios-device"]`.

Structured prerequisite/selection diagnostics:
- platform/target conflict => `{:error, "--target ios-device conflicts with --platform android. Use an android target or omit --target."}`
- invalid target => actionable error listing supported targets.
- missing prebuilt runtime mapping => `DalaDev.OtpDownloader.target_info("android-x86_64")` returns actionable error (`unknown OTP target "android-x86_64"... Supported targets: android-arm64, android-arm32, ios-sim, ios-device`), confirming no silent arm64 fallback.

Note: full device/emulator build+install was not executed in this session (toolchain/runtime/device availability not exercised end-to-end here); evidence is resolver/orchestration selection + structured diagnostics + passing dala_dev test suite.

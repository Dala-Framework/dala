# Device Verification Runbook

Repeatable procedure for verifying Dala features on the iOS simulator and Android emulator one by one, recording results in [device_verification_matrix.md](device_verification_matrix.md).

## Prerequisites

- macOS with Xcode command-line tools and a booted iOS simulator.
- Android SDK + `adb` and a booted Android emulator.
- Elixir 1.19+ with Hex; local `dala`, `dala_dev`, and `dala_new` checkouts available.
- Cached OTP runtimes for the targets (under `~/.mob/cache`; verify with `mix dala.doctor`).

Check devices and emulators:

```bash
cd ../dala_dev && mix dala.devices
cd ../dala_dev && mix dala.emulators --list
```

Expected IDs look like `dae36fdd` (iOS simulator) and `emulator-5554` (Android emulator). Pass them to `--device` to target one device.

## Build, deploy, and connect

From the verification app (`examples/verify_app`):

```bash
mix deps.get
mix dala.install              # first-time project setup (dala.exs paths, OTP caches, placeholder icon)
mix dala.doctor               # environment/config/OTP/device diagnostics
mix dala.deploy --native --device dae36fdd     # full iOS simulator build + install + BEAM push
mix dala.deploy --native --device emulator-5554 # full Android emulator build + install + BEAM push
mix dala.deploy --device dae36fdd              # fast BEAM-only push + restart (native already installed)
mix dala.deploy --dry-run --json               # inspect what would be deployed
```

Connect a host Erlang node for `Dala.Test` RPC:

```bash
cd ../dala_dev && mix dala.connect --no-iex
# or from the app project (dala_dev is a dev dep):
mix dala.connect --no-iex --name dala_verify@127.0.0.1
```

Useful lifecycle/log commands:

```bash
mix dala.reset --device emulator-5554          # stop app(s) + clear logcat
mix dala.reset --device emulator-5554 --data   # also wipe app data (iOS sim uninstall)
mix dala.logs --last 100 --level debug         # recent cluster/node logs
```

## Per-feature exercise and pass criteria

Run features in tier order (P0 → P3), both targets, and record each row as you go. Use `Dala.Test` for exact BEAM state first, then screenshots/UI dumps only for layout/rendering checks. Evidence for a `PASS` includes device/build identity and observed state/result; for `FAIL` include expected vs actual and reproduction; for `UNSUPPORTED` include reason and fallback behavior verified.

### P0 — Core runtime

1. **Build/deploy/launch**: run `mix dala.deploy --native --device <id>`; pass when build succeeds, app installs/launches, and the app screen renders.
2. **BEAM boot/logs**: check device logs (`mix dala.logs --last 100`, `beam_stdout.log` on iOS, `adb logcat` on Android); pass when bootstrap steps 1–5 succeed and no crash/splash hang.
3. **Distribution/`Dala.Test` RPC**: connect and assert `Dala.Test.screen(node)`, `assigns`, `tree`, `find`, `inspect`, `wait_until`, `logs`, `set_log_level`; pass when each returns expected state without crashing the node.
4. **Protocol v4 full-tree render**: launch app, confirm `inspect/tree` and on-device UI reflect initial tree; run Elixir protocol tests and both native host harnesses:
   ```bash
   mix test test/dala/protocol test/dala/renderer_test.exs
   ./ios/tests/run_protocol_harness.sh
   ./android/tests/run_protocol_harness.sh
   ```
5. **Patch/fallback**: trigger a state change; pass when patch frame is applied or native reports not-supported and renderer falls back to full-tree render and UI updates (Android currently expected to use fallback).
6. **Layout hash**: confirm layout_hash in encoded tree matches canonical hash and native decoded node renders/layout updates after prop/style change.
7. **Tap round-trip**: tap via `Dala.Test.tap(node, :tag)` and/or device UI; pass when Elixir handler updates assigns and on-device UI reflects the updated state.

### P1 — UI and app model

1. **UI catalog**: open the component gallery screen in the verification app; for each component row verify primary content/props render and documented interactions emit expected events/socket messages. Record per-component status in the component table.
2. **New interaction components**: exercise `dropdown_select`, `link`, `pager`, `rich_text`, `swipe_actions`; confirm the BEAM receives `on_change`/`on_tap`/`on_action` events and updates assigns/UI.
3. **Styling/theming**: switch dark/light/accent/tokens; verify BEAM state plus visual change; document any platform limitations.
4. **Navigation/lifecycle**: drive push/pop/pop_to_root/reset, tab switching, modal open/dismiss; verify `Dala.Test.get_nav_history`/screen/assigns and UI.
5. **Events**: trigger handlers, throttle/debounce, and event trace; verify expected counts/payloads via assigns/logs.
6. **Spark DSL**: compile/render DSL screens and run `mix dala.verify --dsl --strict`; pass when no strict warnings/errors and screen state matches DSL.
7. **PubSub**: broadcast to subscribed screen; verify assign/UI update via `Dala.Test.wait_until`.
8. **Dev tooling**: exercise `Dala.Test.logs`/`set_log_level`, designer preview/codegen, and DSL verify output; verify documented outputs and files.

### P2 — Data/platform/messaging/plugins

1. **Storage**: exercise `Dala.Storage` resolve_dir/dir/resolve_path, write/read/list/delete round-trip for each core location; pass on absolute path + contents round-trip; verify safe relative path rejection (`{:error, :invalid_path}`) and unsupported platform location behavior.
2. **Blobs/async**: exercise blob create/read/write/release and async file-picker/photo-save result messages where supported; unavailable native pieces must return documented structured result/error, not crash.
3. **Setup**: run `Dala.Setup.requirements/1`, `check/2`, `apply/2` (`:check_only` first), `diagnostic/0`, `print_diagnostic/0`, unknown-feature error; verify normalized status maps and idempotent apply.
4. **Platform APIs**: exercise permissions request behavior, settings/state put/get persistence, clipboard get/set, linking open URL, notifications, background keep-alive; mark simulator/emulator limitations `UNSUPPORTED` with fallback verified.
5. **Message bus**: build/validate/match envelopes, reject invalid, dispatch via PubSub and `Dala.Message.Ingress`, inspect trace; verify expected receives/errors.
6. **Plugins**: compare DSL styles, duplicate rejection, register/lookup/lifecycle transitions, dependency/conflict errors, manifest/protocol decode bounds, auto-registration filtering, native-view event dispatch; verify state/registry results.

### P3 — Device/media/ML

For each feature, verify on targets where supported; otherwise record `UNSUPPORTED` with reason and confirm the documented fallback/no-crash path (host/test env or simulator) returns structured result instead of raising.

1. **Device/hardware**: Bluetooth state/scan, WiFi state, NFC, biometric, wakelock, motion, location, scanner.
2. **Media**: camera preview/capture, photos picker/save, video/audio, GPU surface, media processor.
3. **ML**: `Dala.ML.setup/0`, backend selection/availability, CoreML/ONNX not-supported behavior, Burn/GPU compute availability/fallbacks.

## Recording results

For each verification session create/update `docs/device_verification_runs/<YYYY-MM-DD>.md` with: date, simulator/emulator identity, verification app/build id, commands run, per-feature steps/observed results, evidence paths/commands, failures with owning repo + regression test + re-verification outcome. Then update `docs/device_verification_matrix.md` statuses and evidence references.

Matrix update format:

| ID | Feature | iOS simulator | Android emulator | Notes/limitations | Evidence |
|----|---------|---------------|------------------|-------------------|----------|
| P0.1 | Build/deploy/launch | PASS | PASS | build id `...` | run log 2026-... §P0.1 |

Fix discipline: capture evidence before fixing; add failing regression test; fix in owning repo (`dala`, `dala_dev`, or `dala_new`); rebuild native if needed; re-run the feature on every failing target; run `mix format && mix credo --strict` and relevant tests in touched repos; update matrix/changelog/guides with the change.


## Host verification (no device/hardware)

Run the consolidated host suite before device verification:

```bash
bash scripts/run_host_verification.sh
```

This runs:
- `mix test test/dala/protocol test/dala/ui/renderer_scalar_test.exs test/dala/ui/renderer_encoder_test.exs`
- `cd native/dala_nif && RUSTFLAGS="-D warnings" cargo test --lib`
- `cd native/dala_beam && RUSTFLAGS="-D warnings" cargo test`
- `bash android/tests/run_protocol_harness.sh` (`javac -Xlint:all -Werror` host harnesses)
- iOS host harnesses/typecheck (`bash ios/tests/run_protocol_harness.sh`, `run_node_harness.sh`, `run_ble_state_harness.sh`, `run_motion_state_harness.sh`, `run_nfc_payload_harness.sh`, `run_swift_typecheck.sh` with `-Werror`/`-warnings-as-errors`)

Hardware/permission behaviors that still require simulator/emulator/device verification: real BLE scans/connections/notifications, WiFi radio state/scan results, motion sensor timing on device, NFC antenna reads, camera/photos/mic permission dialogs, and end-to-end BEAM boot on physical targets.

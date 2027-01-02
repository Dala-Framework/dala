# Device Verification Matrix

Tracks feature-by-feature verification of Dala on the booted iOS simulator and Android emulator. See [device_verification_runbook.md](device_verification_runbook.md) for how to run and update this matrix.

## Status definitions

- `PASS` — feature behaved according to its documented contract on the target, with evidence recorded.
- `FAIL` — observed behavior contradicted the documented contract. Must carry reproduction/evidence and either an issue reference or be fixed and re-verified to `PASS`.
- `UNSUPPORTED` — target lacks required hardware/OS capability. Must state the reason and confirm the documented fallback/no-crash behavior where applicable.
- `PENDING` — not yet exercised on this target.

## Evidence fields

Each verified row records in the dated run log (`docs/device_verification_runs/<date>.md`):

- Target device and OS/build identity (simulator UDID / emulator serial + AVD name).
- Verification app commit/version and native build identity.
- Exercise steps/commands.
- Observed outcome (BEAM state via `Dala.Test`, logs, screenshots/UI dump paths where visual behavior matters).
- For failures: expected vs actual, owning repo, regression test reference, fix commit, re-verification result.

## Feature matrix

> 2027-01-02 (harden-native-platform-runtime / task 5.6): Native rebuild + device re-verification **BLOCKED** by local OTP cache/preflight issues (iOS sim OTP missing `aarch64-apple-iossimulator` includes; Android OTP JNI libs not 16 KB page-size compatible). Android BEAM-only deploy pushed but runtime hit NIF mismatch (`background_stop/0` missing) against old installed native lib; no device rendering/interaction/capability verification completed. See [device_verification_runs/2027-01-02.md](device_verification_runs/2027-01-02.md).

| ID | Tier | Feature area | iOS simulator | Android emulator | Notes / limitations | Evidence |
|----|------|--------------|---------------|------------------|---------------------|----------|
| P0.1 | P0 Core runtime | Build / deploy / launch | PASS | PASS | Native deploy fixed (iOS NIF force-load/launcher/inetrc; Android Rust staticlibs+CMake+JNI bridge/cache). | docs/device_verification_runs/2026-12-27.md |
| P0.2 | P0 Core runtime | BEAM boot and startup logs | PASS | PASS | beam_stdout/logcat show migrations + boot; no splash hang. | docs/device_verification_runs/2026-12-27.md |
| P0.3 | P0 Core runtime | Erlang distribution + `Dala.Test` RPC (`screen`, `assigns`, `tree`, `find`, `inspect`, `wait_until`, `logs`, `set_log_level`) | PASS | PASS | iOS cookie `dala_secret`; Android cookie md5(app name). RPC surface exercised on both. | docs/device_verification_runs/2026-12-27.md |
| P0.4 | P0 Core runtime | Binary protocol v4 full-tree rendering | PASS | PASS | Host tests 53/0 + iOS/Android harness 11/11; on-device trees rendered. | docs/device_verification_runs/2026-12-27.md |
| P0.5 | P0 Core runtime | Patch frame / documented full-tree fallback | PASS | PASS | iOS patch path observed; Android logs unsupported-patch fallback and UI still updates. | docs/device_verification_runs/2026-12-27.md |
| P0.6 | P0 Core runtime | Layout hash handling | PARTIAL | PARTIAL | Covered by protocol tests + rerender; no dedicated on-device hash assertion. | docs/device_verification_runs/2026-12-27.md |
| P0.7 | P0 Core runtime | Basic tap event round-trip (tap → handler → state → UI update) | PASS | PASS | Native/BEAM taps updated counter/state on both; UI text changed. | docs/device_verification_runs/2026-12-27.md |
| P1.1 | P1 UI & app | UI catalog components (see component table below) | PASS (smoke) | PASS (smoke) | All 58 kinds present in gallery tree; representative interactions/events verified via Dala.Test on both. Not every prop permutation. | run log 2026-12-27 |
| P1.2 | P1 UI & app | New interaction components: `dropdown_select`, `link`, `pager`, `rich_text`, `swipe_actions` end-to-end with BEAM round-trip | PASS (smoke) | PASS (smoke) | dropdown/page/search/slider/text/swipe/change events + link/button taps round-tripped on both. | run log 2026-12-27 |
| P1.3 | P1 UI & app | Styling and theming (tokens, dark/light, accent override, layout props) | PASS (smoke) | PASS (smoke) | Theme handlers/state changes verified; token color resolution fixed (regression test). | run log 2026-12-27 |
| P1.4 | P1 UI & app | Screen lifecycle, navigation stacks, tab bar, modal, nav history | PASS (smoke) | PASS (smoke) | push/pop/reset/modal toggle verified on both. Tab bar not in verify app (component rendered in gallery). | run log 2026-12-27 |
| P1.5 | P1 UI & app | Event handlers, throttling, tracing | PARTIAL | PARTIAL | Handlers/tap/change round-trip verified; throttle parse verified; trace not exercised. | run log 2026-12-27 |
| P1.6 | P1 UI & app | Spark DSL rendering and `mix dala.verify --dsl --strict` | PASS | PASS | `mix dala.verify --dsl --strict` passes for verify_app; DiceScreen DSL mount/render fixed. | run log 2026-12-27 |
| P1.7 | P1 UI & app | PubSub screen updates | PARTIAL | PARTIAL | PubSub broadcast API exercised; no dedicated subscribed-screen assertion. | run log 2026-12-27 |
| P1.8 | P1 UI & app | Dev tooling: runtime log buffer/level, designer preview/codegen, DSL verification output | PARTIAL | PARTIAL | logs/set_log_level verified on both; DSL verify output verified; designer/codegen not exercised. | run log 2026-12-27 |
| P2.1 | P2 Data/platform | Storage locations (`:temp`, `:documents`, `:cache`, `:app_support`, platform locations), safe relative paths, file round-trips | PASS (smoke) | PASS (smoke) | resolve_dir/read/write/delete/bad-path verified on both. | run log 2026-12-27 |
| P2.2 | P2 Data/platform | Blob operations and async result delivery | PARTIAL | PASS (smoke) | Blob create/base64/slice/release verified; async picker/save flows not exercised. | run log 2026-12-27 |
| P2.3 | P2 Data/platform | `Dala.Setup` checks/apply/requirements/diagnostics | PASS (smoke) | PASS (smoke) | requirements/check/unknown handled; runtime checks structured. | run log 2026-12-27 |
| P2.4 | P2 Data/platform | Permissions, settings, state, clipboard, linking, notifications, background | PARTIAL | PARTIAL | settings/state/clipboard/permissions check verified; linking can_open? verified on Android; notifications/background not fully exercised. | run log 2026-12-27 |
| P2.5 | P2 Data/platform | Message bus envelope helpers, validation, PubSub dispatch, native/device ingress, trace | PASS (smoke) | PASS (smoke) | validate/match/dispatch/receive verified; trace not deeply exercised. | run log 2026-12-27 |
| P2.6 | P2 Data/platform | Plugin DSL normalization, registry/lifecycle, manifest/protocol decoding, auto-registration, native-view events | PARTIAL | PARTIAL | Registry empty/no-crash verified; no plugin fixtures exercised end-to-end. | run log 2026-12-27 |
| P2.7 | P2 Data/platform | Local persistence (CubDB): rounds persist newest-first across restart; no SQLite NIF/exqlite artifacts; legacy `app.db` untouched | PASS | PASS | Native rebuild + deploy on both; 2 rounds played and reloaded after restart; CubDB store at `cubdb/0.cub`; iOS binary/APK/runtime clean of SQLite NIF artifacts. | docs/device_verification_runs/2026-12-28-cubdb-persistence.md |
| P3.1 | P3 Device/media/ML | Bluetooth, WiFi, NFC, biometric, wakelock, motion, location, scanner | PARTIAL/UNSUPPORTED | PARTIAL | iOS sim: BT unknown, WiFi unavailable, NFC false, wakelock OK, motion false (structured). Android emu: BT powered_on, WiFi connected, NFC false, wakelock OK, motion available. Biometric/location/scanner APIs not deeply exercised. | run log 2026-12-27 |
| P3.2 | P3 Device/media/ML | Camera, photos, video/audio, GPU surface, media processor | UNSUPPORTED/PARTIAL | UNSUPPORTED/PARTIAL | No interactive camera/photos/video/audio flows on emulators; media GPU pipeline returns structured unavailable (`ex_cubecl_unavailable`). | run log 2026-12-27 |
| P3.3 | P3 Device/media/ML | ML setup/backend selection, CoreML/ONNX, Burn/GPU compute availability/fallbacks | PASS (fallback) | PASS (fallback) | Setup/backends/verify return structured results without Nx/ExBurn/GPU; ONNX available, Burn/GPU unavailable, no crash. | run log 2026-12-27 |

## UI component catalog matrix

Per-component results required by tasks 3.1/3.2 (all 58 component kinds). Each row status applies to rendering of primary content/props and documented interaction where applicable.

| Component | iOS simulator | Android emulator | Notes |
|-----------|---------------|------------------|-------|
| activity_indicator | PENDING | PENDING | |
| app_bar | PENDING | PENDING | |
| avatar | PENDING | PENDING | |
| badge | PENDING | PENDING | |
| bottom_sheet | PENDING | PENDING | |
| box | PENDING | PENDING | |
| button | PENDING | PENDING | |
| camera_preview | PENDING | PENDING | |
| card | PENDING | PENDING | |
| carousel | PENDING | PENDING | |
| checkbox | PENDING | PENDING | |
| chip | PENDING | PENDING | |
| column | PENDING | PENDING | |
| date_picker | PENDING | PENDING | |
| divider | PENDING | PENDING | |
| empty_state | PENDING | PENDING | |
| fab | PENDING | PENDING | |
| grid | PENDING | PENDING | |
| icon | PENDING | PENDING | |
| icon_button | PENDING | PENDING | |
| image | PENDING | PENDING | |
| list | PENDING | PENDING | |
| list_item | PENDING | PENDING | |
| menu | PENDING | PENDING | |
| modal | PENDING | PENDING | |
| native_view | PENDING | PENDING | |
| nav_bar | PENDING | PENDING | |
| nav_drawer | PENDING | PENDING | |
| nav_rail | PENDING | PENDING | |
| pressable | PENDING | PENDING | |
| progress_bar | PENDING | PENDING | |
| radio | PENDING | PENDING | |
| refresh_control | PENDING | PENDING | |
| row | PENDING | PENDING | |
| safe_area | PENDING | PENDING | |
| scroll | PENDING | PENDING | |
| search_bar | PENDING | PENDING | |
| segmented_button | PENDING | PENDING | |
| skeleton | PENDING | PENDING | |
| slider | PENDING | PENDING | |
| snackbar | PENDING | PENDING | |
| spacer | PENDING | PENDING | |
| status_bar | PENDING | PENDING | |
| stepper | PENDING | PENDING | |
| switch | PENDING | PENDING | |
| tab_bar | PENDING | PENDING | |
| text | PENDING | PENDING | |
| text_field | PENDING | PENDING | |
| time_picker | PENDING | PENDING | |
| toggle | PENDING | PENDING | |
| tooltip | PENDING | PENDING | |
| video | PENDING | PENDING | |
| webview | PENDING | PENDING | |
| dropdown_select | PENDING | PENDING | |
| link | PENDING | PENDING | |
| pager | PENDING | PENDING | |
| rich_text | PENDING | PENDING | |
| swipe_actions | PENDING | PENDING | |

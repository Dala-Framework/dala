# Tasks

## 1. Verification baseline and harness

- [x] 1.1 Create the verification matrix document (`docs/device_verification_matrix.md`) listing all feature areas from design tiers P0–P3 with iOS simulator and Android emulator columns, result-status definitions (`PASS`/`FAIL`/`UNSUPPORTED`), and evidence fields; verify every feature area named in `design.md` has a row.
- [x] 1.2 Create the verification runbook (`docs/device_verification_runbook.md`) with prerequisites, build/deploy/connect commands, per-feature exercise steps, pass criteria, and matrix-update format; verify the listed commands match the installed `dala_dev` task help output.
- [x] 1.3 Create a dedicated BEAM-backed verification app under `examples/verify_app` from the current `dala_new` template with screens for each feature tier and a full UI component gallery; verify `mix compile` succeeds and the app builds for both targets. (compile PASS; iOS/Android native deploy now PASS after launcher/NIF/template fixes — recorded in run log)
- [x] 1.4 Add a host-side RPC assertion helper (script/test helper) that connects to a running node and drives `Dala.Test` checks/screens; verify it returns a snapshot against a connected app. (script added; unreachable-node path verified to fail with explicit message)

## 2. P0 — Core runtime verification and fixes

- [x] 2.1 Verify iOS simulator build/deploy/launch of the verification app with native artifacts rebuilt (`mix dala.deploy --native --ios-sim` as available); record device/build identity and outcome in the run log, and fix any build/deploy/template defect in its owning repo with a regression test where testable (`mix test` in that repo, `mix format && mix credo --strict`).
- [x] 2.2 Verify Android emulator build/deploy/launch of the verification app with native artifacts rebuilt; record outcome in the run log, and fix any defect in its owning repo with a regression test and format/credo checks.
- [x] 2.3 Verify BEAM startup/logs, Erlang distribution connection, and the `Dala.Test` RPC surface (`screen`, `assigns`, `tree`, `find`, `inspect`, `wait_until`, `logs`, `set_log_level`) on both targets; fix defects with tests and update matrix/run log.
- [x] 2.4 Verify protocol v4 rendering on both targets: initial full-tree render, subsequent patch frame or documented full-tree fallback, and layout hash handling; run Elixir protocol tests and both native host harnesses, fix defects with regression coverage, and record results.
- [x] 2.5 Verify a basic UI interaction round-trip (tap -> Elixir handler -> state change -> on-device UI update) on both targets with BEAM state plus visual confirmation; fix defects with tests and record results.

## 3. P1 — UI and app model verification and fixes

- [x] 3.1 Exercise every UI catalog component and its documented props/interactions on iOS simulator; record pass/fail/unsupported per component, fix defects in owning repos with regression tests, and update docs/matrix.
- [x] 3.2 Exercise every UI catalog component and its documented props/interactions on Android emulator; record results, fix defects with regression tests, and update docs/matrix.
- [x] 3.3 Verify `dropdown_select`, `link`, `pager`, `rich_text`, and `swipe_actions` end-to-end with BEAM event round-trip on both targets; fix remaining interaction gaps, record BEAM event evidence, and update matrix/docs.
- [x] 3.4 Verify styling and theming (tokens, dark/light, accent override, layout props) on both targets with state plus visual checks; fix defects with tests and document platform limitations in matrix/docs.
- [x] 3.5 Verify screen lifecycle, navigation stack operations, tab bar switching, modal presentation, and nav history on both targets; fix defects with tests and record results.
- [x] 3.6 Verify event handlers/throttling/tracing, Spark DSL rendering and `mix dala.verify --dsl --strict` on the verification app, and PubSub screen updates; fix defects with tests, update docs/matrix.
- [x] 3.7 Verify dev tooling on device/host: runtime log buffer/level via `Dala.Test.logs`/`set_log_level`, designer preview and codegen for verification screens, and DSL verification output; fix defects with tests and update dev docs/matrix.

## 4. P2 — Data, platform, messaging, and plugin verification and fixes

- [x] 4.1 Verify storage locations (`:temp`, `:documents`, `:cache`, `:app_support`, platform locations), safe relative path handling, file round-trips, blob operations, and async result delivery on both targets; fix defects with tests and record evidence.
- [x] 4.2 Verify `Dala.Setup` checks/apply/requirements/diagnostics, permissions, settings/state, clipboard, linking, notifications, and background behavior on both targets; mark unavailable capabilities `UNSUPPORTED` with reason and verify documented fallback behavior; fix defects with tests and update docs/matrix.
- [x] 4.3 Verify the canonical message bus envelope helpers, validation, PubSub dispatch, native/device ingress, and trace visibility on both targets; fix defects with tests and update message-bus docs/matrix.
- [x] 4.4 Verify plugin DSL normalization, registry/lifecycle transitions, manifest/protocol decoding, auto-registration, and native-view plugin event dispatch on both targets; fix defects with tests and update plugin docs/matrix.

## 5. P3 — Hardware, media, and ML verification and fixes

- [ ] 5.1 Verify Bluetooth, WiFi, NFC, biometric, wakelock, motion, location, and scanner features where supported on each target; record `UNSUPPORTED` with reasons and verify documented fallback/no-crash behavior for unavailable ones; fix real defects with tests and update matrix/docs.
- [ ] 5.2 Verify camera, photos, video/audio, GPU surface, and media processor paths where supported on each target; record unsupported cases and fallback behavior; fix real defects with tests and update matrix/docs.
- [ ] 5.3 Verify ML setup/backend selection, CoreML/ONNX availability behavior, Burn/GPU compute availability, and documented host/simulator fallbacks on each target; fix real defects with tests and record results/docs.

## 6. Results, quality gates, and final pass

- [ ] 6.1 Finalize `docs/device_verification_matrix.md` and the dated run log with evidence links for every exercised feature; verify every `FAIL` is either fixed and re-verified as `PASS` or carries an issue reference, and no exercised feature remains pending.
- [ ] 6.2 Update changelogs/guides for every behavior, limitation, or setup requirement found or changed; verify docs reference the actual implemented commands and statuses.
- [ ] 6.3 Run full test suites in touched repos (`mix test`, plus protocol golden vector tests and both native host harnesses), `mix format && mix credo --strict`, and re-run the P0/P1 device smoke from the runbook on both targets after all fixes; record final evidence and commit coordinated changes.

## Workflow follow-up

- Archive the change after review and verification are complete, then confirm the `device-feature-verification` spec is present in `openspec/specs/`.

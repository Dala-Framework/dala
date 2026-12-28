# Design

## Context

See `proposal.md` for motivation. Current state discovered while planning:

- A booted iOS simulator (iPhone 16 Pro, iOS 18.5) and Android emulator (`emulator-5554`, Pixel 9 Pro / API 36) are available.
- OTP runtime caches exist under `~/.mob/cache` (`otp-ios-sim-*`, `otp-android-*`, `otp-android-arm32-*`).
- `examples/demo_app` exists (Spark DSL screens: home/profile/settings/forms/detail/modal) but does not cover all feature areas.
- The archived `native-ui-component-parity` change verified the 5 new components only with UI-only smoke harnesses on both platforms; the BEAM event round-trip and full BEAM app build were explicitly not exercised.
- Release 0.12.0 changed the binary protocol to v4 (breaking), made render dispatch full-tree-first with patch fallback, restored NIF wrappers, and hardened storage/setup/plugin/message-bus/ML paths — all unverified end-to-end on device.
- Tooling lives across repos: runtime/native in `dala`; build/deploy/connect in `dala_dev`; project and native templates in `dala_new`.

## Goals / Non-Goals

**Goals:**
- Verify each documented framework feature area one by one on a real BEAM-backed app on both iOS simulator and Android emulator.
- Produce a recorded, repeatable verification matrix with pass/fail/unsupported status and evidence.
- Fix every real defect in its owning repository, rebuild when needed, re-verify on device, and add automated regression coverage.
- Keep the verification app and runbook in the repo so future releases can rerun the pass.

**Non-Goals:**
- Physical iOS/Android devices (not available for this pass); their build paths remain untouched except where a shared fix requires it.
- New framework features beyond fixes required to satisfy documented contracts.
- Replacing or redesigning the binary protocol; protocol remains v4 with golden vectors as the parity gate.
- Treating simulator/emulator hardware limitations as framework failures; they are recorded as unsupported/inapplicable with documented fallback behavior checked.

## Decisions

### 1. Use a dedicated BEAM-backed verification app, not UI-only harnesses
**Decision:** Add a verification app under `examples/` (e.g. `examples/verify_app`) generated from the current `dala_new` template and extended with one screen per feature area plus a full component gallery. Build, deploy, and run it on both targets with the real BEAM runtime.
**Rationale:** The archived smoke runs skipped BEAM boot, event round-trips, NIF calls, and distribution. A dedicated app also doubles as an on-device regression target for later runs.
**Alternative:** Extend `examples/demo_app` only — rejected because it mixes demo intent with verification screens and lacks coverage for storage/setup/plugins/dev tools.

### 2. Verify through BEAM state first, visuals only where rendering matters
**Decision:** Drive interactions with `Dala.Test` over Erlang distribution (`screen`, `assigns`, `tree`, `find`, `tap`, `navigate`, `wait_until`, `logs`) and confirm state changes; take simulator/emulator screenshots or UI dumps only for layout, styling, and native-only rendering checks.
**Rationale:** Matches the repo's agentic workflow; exact, fast, and distinguishes Elixir state bugs from native rendering bugs.
**Alternative:** Screenshot/accessibility-only verification — rejected as slow and ambiguous about which layer failed.

### 3. Prioritized verification matrix with explicit applicability
**Decision:** Structure the matrix in priority tiers, verifying in order so core failures are fixed before higher-level features are attempted:
- **P0 — Core runtime**: build/deploy/launch, BEAM boot/splash, dist connection, `Dala.Test` RPC, protocol v4 full-tree + patch/fallback rendering, basic render + tap event round-trip.
- **P1 — UI & app model**: UI catalog components (all declared kinds, props, interactions, especially `dropdown_select`, `link`, `pager`, `rich_text`, `swipe_actions`), styling/theming, screen lifecycle, navigation stacks/tab bar/modal, events, Spark DSL and `mix dala.verify --dsl`, dev tooling (`Dala.Test` inspection/logs/log level, designer preview/codegen).
- **P2 — Data & platform APIs**: storage locations/files/blobs/async results, `Dala.Setup` checks/apply/diagnostics, settings/state/clipboard/linking/permissions/notifications/background, message bus/PubSub, plugin lifecycle/registry/manifest.
- **P3 — Device, media & ML**: Bluetooth, WiFi, NFC, biometric, wakelock, motion, location, scanner, camera/photos/video/audio, ML backends/CoreML/ONNX/Burn/GPU compute — where hardware or simulator capability is unavailable, record `UNSUPPORTED` with reason and verify documented fallback/no-crash behavior.
**Rationale:** Stops the sweep from being blocked by an early core failure and makes coverage auditable.
**Alternative:** Ad-hoc exploration — rejected because it produces no reproducible coverage record.

### 4. Record results in a versioned matrix and run log
**Decision:** Add `docs/device_verification_matrix.md` with one row per feature and columns for iOS simulator, Android emulator, notes/limitations, and evidence reference; record dated run details (device/build identity, steps, observed results, evidence paths/commands) in `docs/device_verification_runs/<date>.md`. Statuses: `PASS`, `FAIL`, `UNSUPPORTED`, plus owner/repo and regression test reference for fixes.
**Rationale:** Keeps the artifact reviewable in git and makes pass criteria explicit.
**Alternative:** External spreadsheet — rejected; not discoverable with the code.

### 5. Fix discipline and cross-repo ownership
**Decision:** For every FAIL: capture evidence first, identify the owning repo (runtime/native in `dala`; build/deploy in `dala_dev`; templates in `dala_new`), write a failing automated test where feasible, fix, rebuild native artifacts when required, re-run the device check on every failing target, and record the result. Batch any cross-repo changes together per AGENTS rule 5. Protocol changes are avoided; if native decoding changes, golden vectors and host harnesses must pass and native bridges rebuilt together. Follow repo rules: `mix format && mix credo --strict`, lazy default args, runtime-compiled regex on OTP 28, iOS sim vs device build path separation, TDD in `dala_dev`.
**Rationale:** Prevents "fix by detection loss" and keeps fixes verifiable and plural-repo coherent.
**Alternative:** Patch only the example app or loosen assertions — rejected; that hides framework defects.

### 6. Repeatable runbook and automation seam
**Decision:** Add a runbook (`docs/device_verification_runbook.md`) documenting prerequisites (booted simulator/emulator, OTP caches, dala_dev archive/dev deps), build/deploy commands (`mix dala.deploy --native --ios-sim` / `--android-emu`, `mix dala.connect --no-iex`), per-feature exercise steps, pass criteria, and how to update the matrix. Where practical, encode RPC assertions as a reusable Elixir script or test helper invoked against the connected node.
**Rationale:** Turns one-off manual verification into a repeatable release gate.
**Alternative:** Free-form notes in chat — rejected; not durable.

## Risks / Trade-offs

- **Full BEAM build/deploy may be blocked** by missing runtime wiring or template build references (noted in archived parity change) → treat build/deploy as the first P0 feature to fix; the OTP caches already exist, so resolve wiring before any upper-tier checks.
- **Simulator/emulator hardware gaps** (Bluetooth on iOS sim, NFC, camera, real GPU/ML backends) → record `UNSUPPORTED` with reason and verify fallback paths; do not fake passes.
- **Cross-repo drift** between `dala`, `dala_dev`, `dala_new` templates → make fixes in owning repo and note companion changes; verify generated app from current template, not hand-edited copies only.
- **Long sweep, many findings** → prioritize P0/P1 first, record failures as discovered instead of expanding fixes indefinitely; any unfixed failure remains recorded as `FAIL` with an issue reference.
- **Protocol v4 regression risk while fixing native decode** → golden vectors/harnesses are mandatory checks before considering a native fix done.

## Migration Plan

1. Establish/refresh the verification app and deploy path on both booted targets (P0).
2. Walk the matrix tiers in order, recording results and fixing failures as found.
3. For each fix: regression test, format/lint, rebuild native if needed, re-verify on device, update matrix/run log/changelog/docs.
4. Rollback: verification docs and verification app are additive; per-fix rollback follows normal revert of each code change with its regression test.

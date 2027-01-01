# Design

## Context

See `proposal.md` (Why/What Changes). The repo already contains deployable example apps under `examples/` (`simple_app`, `demo_app`, `ml_app`, `ml_models_app`, `verify_app`) that use `Dala.App` + `Dala.Screen` and map-style UI trees. Existing ML examples demonstrate setup/inference but not a full train→save→load→infer loop. `Dala.Platform.State` (`lib/dala/platform/state.ex`) provides a DETS-backed key/value API (`get/2`, `put/2`, `delete/1`) started automatically by `Dala.App.start/1`. `Dala.ML.Training` provides `train/3`, `evaluate/4`, `save_params/2`, and `load_params/1` over Axon/Nx. No framework behavior changes are in scope; this change adds example-only code and README docs.

## Goals / Non-Goals

**Goals:**
- Add three standalone, deployable Dala native example apps in `examples/` with the same run shape as existing examples (`mix deps.get`, `mix dala.deploy --native --ios-sim|--android-emu`).
- Demonstrate a full on-device ML pipeline in one app: synthetic/sample data generation, Axon model training, weight persistence, weight reload, and UI-driven inference.
- Demonstrate built-in persistence in one app using only `Dala.Platform.State` (no CubDB dependency).
- Demonstrate a simulated real-time stocks dashboard in one app with configurable stock count and update interval, supporting both config/default values and runtime UI controls.
- Keep examples small, deterministic enough to understand, and aligned with existing example conventions.

**Non-Goals:**
- No changes to Dala framework APIs, runtime behavior, native bridges, or build tooling.
- No real market data integration, networking, or brokerage API.
- No large/production ML model, dataset download requirement for the training demo, or GPU-specific training path beyond existing `Dala.ML.setup()` behavior.
- No CubDB dependency in the state example (that pattern is already documented separately).

## Decisions

### 1. Three independent example apps
- **Decision:** Create `examples/ml_training_app/`, `examples/state_app/`, and `examples/stocks_dashboard_app/`, each with its own `mix.exs`, app module, screen(s), and deps.
- **Rationale:** Matches the request (3 separated apps) and keeps each feature easy to run/validate in isolation.
- **Alternatives:** One combined demo app. Rejected because it blurs feature ownership and makes the ML training lifecycle harder to follow.

### 2. ML training app uses `Dala.ML.Training` + small Axon model + synthetic data
- **Decision:** Build a tiny Axon model (small dense regression/classification network) trained on in-process synthetic/sample data. Use `Dala.ML.Training.train/3` for training, `Dala.ML.Training.evaluate/4` for metrics where useful, and `Dala.ML.Training.save_params/2` / `load_params/1` for weight persistence. Run inference through the trained model params in the UI.
- **Rationale:** Directly demonstrates the requested full pipe while using framework ML utility functions already present in the codebase. Synthetic data avoids network/downloads and keeps on-device training fast.
- **Alternatives:** Raw `Axon.Loop` (more boilerplate, less framework-utility demonstration); ExBurn training (heavier/more moving parts for a small example); pre-trained-only inference (does not satisfy training requirement).

### 3. Weight storage uses an app-writable data path
- **Decision:** Persist model weights to a file under an app-writable location resolved at runtime (prefer `Dala.Storage.dir(:documents)` / existing storage-data-dir conventions; fall back to a safe local data path when running off-device). The path is shown/used by the UI actions (save/load).
- **Rationale:** Satisfies "save/load weights" with a real on-device-friendly location and avoids hardcoded host paths.
- **Alternatives:** `Dala.Platform.State` for weights (wrong tool for larger binaries/blobs); project-relative fixed path (not device-safe).

### 4. State app uses only `Dala.Platform.State`
- **Decision:** Implement a small CRUD-like persistent UI (e.g. named items/notes/counter-backed records) backed by `Dala.Platform.State.get/2`, `put/2`, and `delete/1`. Load persisted state on mount; every mutation writes through the framework utility.
- **Rationale:** Matches the clarified requirement ("build-in framework utility") and demonstrates persistence across restart with the simplest framework API.
- **Alternatives:** CubDB-backed store (`guides/data.md` pattern). Rejected because the user explicitly selected built-in framework utility.

### 5. Stocks dashboard uses simulation + config defaults + runtime controls
- **Decision:** Generate stock symbols/prices in memory (random-walk simulation). Read default stock count and update interval from application config (`config/config.exs` / `Application.get_env`) and expose both as runtime UI controls. Apply runtime changes immediately to the running simulation (reseed/resize list; reschedule update timer). Persist the selected config values with `Dala.Platform.State` so runtime choices survive restart; prices remain simulated (not persisted as market history).
- **Rationale:** Satisfies "configurable..." with both runtime controls and config values. Persisting config uses a framework utility without turning the app into a market-data store.
- **Alternatives:** Runtime-only controls (misses "config values"); config-only (misses runtime control); real API data (out of scope/unreliable for example).

### 6. UI/timer patterns follow existing example conventions
- **Decision:** Use `Dala.App`/`Dala.Screen` structure and plain map-based UI trees consistent with `simple_app`/`ml_app` (simple `handle_event`/`handle_info` patterns). Use `Process.send_after` for dashboard ticks to make interval changes explicit and cancel/reschedule-safe.
- **Rationale:** Minimizes cognitive load and matches existing examples; `send_after` avoids stale interval state when users change update frequency.
- **Alternatives:** `:timer.send_interval` (harder to reconfigure cleanly); Spark DSL for all new screens (possible, but not required; ml_models_app already shows DSL style).

## Risks / Trade-offs

- [On-device training is slow / device-dependent] → Keep dataset tiny (small fixed sample set), model small (few dense layers/units), epochs/batch defaults conservative; show progress/status in UI.
- [Axon/Nx behavior differs by backend/platform] → Use `Dala.ML.setup()` in ML example startup and keep model/training path on supported Nx/Axon defaults; surface errors in UI/log.
- [Weight file path/permissions differ on host vs device] → Resolve via runtime storage/data dir API, create parent dir before save, handle load-missing gracefully.
- [Timer leaks or stale ticks after interval/count changes] → Store next-tick ref/config in assigns; schedule via `Process.send_after` and ignore stale ticks when interval/config generation changed.
- [Example drift from framework APIs] → Follow existing example patterns and keep examples minimal; README run commands match existing deploy workflow.

## Migration Plan

- Add new example directories and README entries; no migration/rollback for framework/runtime.
- Rollback is removing the new example directories and README entries (no persisted schema or public API changes).

## Open Questions

- None. The request clarified app count/split, ML pipeline shape, storage choice, stocks configuration mode, and deployable example shape.

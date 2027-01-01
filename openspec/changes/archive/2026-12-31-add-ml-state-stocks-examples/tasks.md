# Tasks

## 1. ML training example app (`examples/ml_training_app`)

- [x] 1.1 Scaffold `examples/ml_training_app/` as a deployable Dala app (`mix.exs` with `:dala` + Axon/Nx deps, application module using `Dala.App`, root screen, config) following existing example conventions; verify the expected files exist and `mix deps.get && mix compile` succeeds in `examples/ml_training_app/`.
- [x] 1.2 Implement the on-device training UI/flow: generate a small synthetic/sample dataset, define a small Axon model, train via `Dala.ML.Training.train/3` with progress/metrics surfaced in the screen, and expose a train action; verify `mix compile` succeeds and the screen code calls `Dala.ML.Training.train/3` (no simulated-only training path).
- [x] 1.3 Implement weight persistence and inference: save trained params with `Dala.ML.Training.save_params/2` to an app-writable runtime path, load with `Dala.ML.Training.load_params/1`, and run UI-driven inference on sample/input values using loaded/trained params; verify `mix compile` succeeds and the save/load/infer handlers are wired to `Dala.ML.Training` APIs.
- [x] 1.4 Add the `ml_training_app` section to `examples/README.md` (purpose, full train/save/load/infer flow, run commands for iOS/Android) and confirm the documented commands match the app's mix project name/paths.

## 2. State example app (`examples/state_app`)

- [x] 2.1 Scaffold `examples/state_app/` as a deployable Dala app (`mix.exs`, application module, root screen, config) following existing example conventions; verify the expected files exist and `mix deps.get && mix compile` succeeds in `examples/state_app/`.
- [x] 2.2 Implement a persistent-state demo using only `Dala.Platform.State` (`get/2`, `put/2`, `delete/1`): load state on mount and provide UI actions that create/update/delete persisted values; verify `mix compile` succeeds and the screen uses `Dala.Platform.State` (no CubDB dependency or direct DETS access in the example).
- [x] 2.3 Add the `state_app` section to `examples/README.md` (what state is persisted, restart expectation, run commands) and confirm the documented commands match the app's mix project name/paths.

## 3. Stocks dashboard example app (`examples/stocks_dashboard_app`)

- [x] 3.1 Scaffold `examples/stocks_dashboard_app/` as a deployable Dala app (`mix.exs`, application module, root screen, config defaults) following existing example conventions; verify the expected files exist and `mix deps.get && mix compile` succeeds in `examples/stocks_dashboard_app/`.
- [x] 3.2 Implement simulated stock price generation and dashboard UI with both configuration sources: default stock count and update interval from app config (`Application.get_env`/config) and runtime UI controls that change stock count and interval immediately; verify `mix compile` succeeds and the UI renders the configured stock list with live updates driven by scheduled ticks.
- [x] 3.3 Persist runtime config selections (stock count/interval) with `Dala.Platform.State` and restore them on mount (prices remain simulated); verify `mix compile` succeeds and config changes survive a restart path through `Dala.Platform.State` load/save handlers.
- [x] 3.4 Add the `stocks_dashboard_app` section to `examples/README.md` (simulation behavior, config defaults + runtime controls, run commands) and confirm the documented commands match the app's mix project name/paths.

## 4. Integration verification

- [x] 4.1 Verify all three new examples compile independently (`mix deps.get && mix compile` in `examples/ml_training_app`, `examples/state_app`, and `examples/stocks_dashboard_app`) and that `examples/README.md` lists all three with run commands; report any environment/dependency blockers encountered.

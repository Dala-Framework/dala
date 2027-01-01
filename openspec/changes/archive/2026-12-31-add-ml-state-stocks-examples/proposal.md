# Proposal

## Why

The `examples/` directory demonstrates basic Dala navigation/UI (`simple_app`, `demo_app`) and simulated or prebuilt-model inference (`ml_app`, `ml_models_app`), but it has no example that exercises a full on-device ML lifecycle, no example focused on the built-in persistent state utility, and no example that stresses real-time UI updates with user-configurable runtime parameters. Adding targeted, deployable examples makes these framework features easier to validate manually on iOS/Android and gives agents/users concrete reference implementations.

## What Changes

- Add `examples/ml_training_app/` — a full deployable Dala native app demonstrating an on-device ML pipeline: train a small Axon model on synthetic/sample data, save trained weights, load weights, and run inference from the UI.
- Add `examples/state_app/` — a full deployable Dala native app demonstrating persisted app state using the built-in `Dala.Platform.State` framework utility (no CubDB dependency).
- Add `examples/stocks_dashboard_app/` — a full deployable Dala native app demonstrating a simulated stocks dashboard with configurable stock count and price-update interval (runtime UI controls and config/default values).
- Update `examples/README.md` to document the three new examples, their purpose, and run commands.
- No changes to Dala framework/library runtime behavior, public APIs, or existing examples.

## Capabilities

### New Capabilities

<!-- None. This change adds example applications only; no new framework capability/spec is introduced. -->

### Modified Capabilities

<!-- None. No existing spec-level requirements change. -->

This change sets `skip_specs: true` in `.openspec.yaml` because it adds example applications and documentation only; there is no spec-level framework behavior change.

## Impact

- Affected code: new directories under `examples/` (`ml_training_app/`, `state_app/`, `stocks_dashboard_app/`) and `examples/README.md`.
- APIs/systems: exercises existing `Dala.App`/`Dala.Screen`/`Dala.Socket` UI flow, `Dala.ML` + Axon/Nx training/inference path, `Dala.Platform.State` persistence, and timer-driven screen updates; does not modify them.
- Dependencies: each new example declares its own `mix.exs` deps (following existing example patterns, e.g. `{:dala, path: "../../"}` and ML deps where needed). No new dependency is added to the Dala library itself.
- Validation surface: manual/device validation via `mix dala.deploy --native --ios-sim` / `--android-emu` per example (consistent with existing examples).

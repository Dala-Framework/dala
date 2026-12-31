# Proposal

## Why

Dala targets iOS and Android, but its ExBurn wrapper is pinned to `ex_burn ~> 0.7` (locked at 0.7.0) and does not surface ExBurn 0.8.0's mobile runtime support. Upgrading to 0.8.0 and exposing its mobile platform/target diagnostics and mobile-serving defaults gives Dala apps a supported way to detect Burn mobile readiness and choose memory-conscious serving settings on-device.

## What Changes

- Bump the optional `ex_burn` dependency from `~> 0.7` to `~> 0.8` and update the lock to 0.8.x.
- Add Dala wrapper API for ExBurn 0.8.0 mobile runtime support: platform/arch detection, canonical target-triple resolution, NIF load/diagnostics reporting, mobile capability flags, and recommended mobile serving options (delegating to `ExBurn.Mobile`).
- Extend the Dala Burn serving wrapper to support and document ExBurn 0.8.0's opt-in `:mobile` serving defaults (`batch_size: 8`, `batch_timeout: 50`, `partitions: 1`, `padding: false`) while preserving explicit-option precedence and existing default behavior.
- Update Burn integration docs/guides and Dala ML status references to reflect ExBurn 0.8.0 and the new mobile runtime surface.
- Add/update tests covering the new wrapper surface and mobile-serving option pass-through/defaulting behavior.

## Capabilities

### New Capabilities
- `ml-burn-mobile-runtime`: Mobile runtime detection, target/NIF diagnostics, capability reporting, and mobile-default serving configuration for the ExBurn/Burn backend in Dala.

### Modified Capabilities
<!-- None. Existing ml-inference/ml-training/ml-developer-api requirement text does not change; this adds a Burn-mobile runtime surface. -->

## Impact

- **Code**: `lib/dala/ml/burn.ex`, `lib/dala/ml/burn/serving.ex`, new `lib/dala/ml/burn/mobile.ex` (or equivalent wrapper location), possibly `lib/dala/ml.ex` summary/helpers.
- **Dependencies**: `mix.exs` (`ex_burn ~> 0.8`), `mix.lock` (ex_burn 0.8.x; brings `rustler_precompiled ~> 0.8.4` via ex_burn).
- **Docs**: `guides/ex_burn.md`, `AGENTS.md` Burn/ML status notes as needed.
- **Tests**: `test/dala/ml/burn_wrappers_test.exs` and/or new burn mobile wrapper tests; existing burn coverage tests may need adjustment for new API.
- **Compatibility**: No breaking API changes expected; existing Dala Burn wrapper calls remain valid. ExBurn 0.8.0 keeps the existing serving API and adds opt-in `:mobile`.

# Design

## Context

Dala wraps ExBurn through `Dala.ML.Burn` and `Dala.ML.Burn.{Serving,Training}` (`lib/dala/ml/burn*.ex`). The dependency is optional (`mix.exs`: `{:ex_burn, "~> 0.7", optional: true}`, locked at 0.7.0). Dala targets iOS/Android where Burn NIF packaging, target selection, and memory limits matter.

ExBurn 0.8.0 adds `ExBurn.Mobile` (platform/arch detection, canonical target-triple resolution with `EX_BURN_TARGET` / `config :ex_burn, :mobile_target` overrides, f32-storage capability reporting, diagnostics including NIF load status/source/path/error and device info) and an opt-in `:mobile` option for `ExBurn.Serving` that applies memory-conscious defaults (`batch_size: 8`, `batch_timeout: 50`, `partitions: 1`, `padding: false`) with explicit-option precedence. ExBurn 0.8.0 also adds `rustler_precompiled` dependency and mobile NIF packaging/loading behavior; those are consumed by upgrading the dependency.

See `proposal.md` for motivation and `specs/ml-burn-mobile-runtime/spec.md` for the behavior contract.

## Goals / Non-Goals

**Goals:**
- Upgrade Dala's ExBurn integration to 0.8.x and keep existing Burn wrapper behavior working.
- Expose ExBurn 0.8.0 mobile runtime diagnostics/inspection in a Dala-native wrapper that is safe to call on unsupported/unloaded runtimes.
- Make mobile-serving defaults available through Dala's Burn serving wrapper without changing existing defaults.
- Document the new mobile runtime surface for Dala app developers.

**Non-Goals:**
- Implementing Burn NIF build/release pipelines inside Dala (ExBurn 0.8.0 owns NIF packaging; Dala consumes it).
- Changing ExBurn's quantization semantics or tensor storage format.
- Adding new training/inference requirements outside the mobile runtime/serving-default surface.
- Auto-selecting mobile serving defaults globally; mobile defaults remain opt-in.

## Decisions

### 1. Add `Dala.ML.Burn.Mobile` as the primary wrapper
- **Decision**: Create `lib/dala/ml/burn/mobile.ex` as `Dala.ML.Burn.Mobile`, mirroring the existing `Dala.ML.Burn.Serving`/`Dala.ML.Burn.Training` module pattern. It delegates to `ExBurn.Mobile` for `platform/0`, `arch/0`, `mobile?/0`, `target_triple/0`, `capabilities/0`, `serving_options/0`, and `diagnostics/0`.
- **Rationale**: Keeps the Burn wrapper surface organized and consistent with existing submodules. The ExBurn 0.8.0 API is already cohesive; a 1:1 wrapper is easy to discover and test.
- **Alternatives**: Put all functions directly on `Dala.ML.Burn`. Rejected as it bloats an already large module and mixes concerns; small convenience delegates on `Dala.ML.Burn` (e.g. `mobile_diagnostics/0`) may be added only if they match existing style, but the canonical location is the submodule.

### 2. Guard optional dependency and missing module safely
- **Decision**: Use the same optional-dependency pattern as existing Burn wrappers (`@compile {:no_warn_undefined, ...}` and/or `Code.ensure_loaded?` checks where needed). Functions that ExBurn.Mobile defines as safe/non-raising remain non-raising; `target_triple/0` preserves ExBurn's `{:ok, triple} | {:error, %ExBurn.Error{}}` contract. When ExBurn.Mobile is not available, wrappers return a clear unavailable error/result (not an exception).
- **Rationale**: `ex_burn` is optional. Dala wrappers must not crash callers when the dependency is absent or not loaded.
- **Alternative**: Hard-require ExBurn.Mobile. Rejected because ex_burn is optional.

### 3. Pass `:mobile` through serving wrappers unchanged
- **Decision**: Keep `Dala.ML.Burn.Serving.build/2` and `new/2` delegating options to `ExBurn.Serving` (which already supports `:mobile` in 0.8.0). Update wrapper docs/typespecs to mention `:mobile` and the default-precedence rule. No Dala-side reimplementation of default merging.
- **Rationale**: ExBurn 0.8.0 already owns the merge semantics and explicit-option precedence; duplicating them would drift.
- **Alternative**: Recompute mobile defaults in Dala. Rejected as duplication.

### 4. Bump dependency to `~> 0.8`
- **Decision**: Update `mix.exs` to `{:ex_burn, "~> 0.8", optional: true}` and refresh `mix.lock` to 0.8.x.
- **Rationale**: Required for `ExBurn.Mobile` and serving `:mobile` option. Minor-version bump within 0.x; existing 0.7 APIs used by Dala remain present.
- **Alternative**: Support both 0.7 and 0.8 with runtime feature detection. Rejected as unnecessary complexity for an optional dep already being intentionally upgraded.

### 5. Document as mobile runtime support, not reduced-precision storage
- **Decision**: Docs will explicitly reflect ExBurn 0.8.0 semantics: quantization is value-rounding only, NIF tensor storage remains f32, and mobile diagnostics expose these capability flags.
- **Rationale**: ExBurn 0.8.0 clarified this to avoid misleading claims; Dala must not reintroduce ambiguity.

## Risks / Trade-offs

- [ExBurn 0.8.x API drift] → Mitigation: wrapper delegates to ExBurn.Mobile/Serving APIs verified from 0.8.0 source; tests mock/guard around availability and assert pass-through contracts.
- [Optional dep absent at compile/runtime] → Mitigation: follow existing `@compile {:no_warn_undefined, ...}` and safe availability patterns; no hard compile-time dependency on ExBurn.Mobile.
- [mix.lock bump pulls rustler_precompiled] → Mitigation: expected (ex_burn 0.8.0 declares it); lock update is limited to the dependency resolution required by ex_burn 0.8.0.
- [Docs become stale again] → Mitigation: update `guides/ex_burn.md` version/status section and AGENTS ML notes in the same change.

## Migration Plan

1. Bump `ex_burn` dep/lock.
2. Add `Dala.ML.Burn.Mobile` wrapper and small doc/API updates in `Dala.ML.Burn.Serving` (and `Dala.ML.Burn` convenience only if needed).
3. Add tests for mobile wrapper delegation/shape and serving mobile option pass-through.
4. Update `guides/ex_burn.md` and relevant AGENTS status notes.
5. Run targeted tests (`test/dala/ml/burn_wrappers_test.exs`, new mobile tests) and `mix format && mix credo --strict` for touched files.

Rollback: revert dep bump and wrapper/docs/test additions; no data migration.

## Open Questions

- None. (The wrapper location follows existing module pattern; mobile defaults remain opt-in per ExBurn 0.8.0.)

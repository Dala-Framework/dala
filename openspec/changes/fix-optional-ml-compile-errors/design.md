# Design

## Context

See `proposal.md` — Why. Dala declares `nx`, `axon`, `ex_burn`, `ex_cubecl` (and related) as optional deps (`mix.exs`) and ML modules are intended to be runtime-guarded. In a real app that does not install those optional deps (reproduced in `/Volumes/Manh500G1/Dala/test_proj/hello`, Elixir ~1.18, `{:dala, "~> 0.15.0"}` only), compiling the `:dala` dependency fails under Elixir 1.18 type checking:

- `error`: `%ExBurn.Model{}` struct pattern at `lib/dala/ml/pipeline.ex:467` (`Dala.ML.Pipeline.train_model/5`).
- `error`: `%Nx.Tensor{}` struct pattern at `lib/dala/ml/pipeline.ex:906` (`Dala.ML.Pipeline.to_number/1`).
- Compiler ends with `== Type checking failed with errors ==` / `could not compile dependency :dala`.

The same compile also emits many optional-dep undefined-module warnings (Nx/Axon/ExCubecl/ExBurn.*). The user-reported warnings include unguarded `ExBurn.NifHelper.gpu_available/0` and `ExBurn.NifHelper.device_name/0` calls at `lib/dala/ml/burn.ex:885,892`; unlike nearby `Dala.ML.Burn` functions they do not guard on `available?/0` or module availability.

## Goals / Non-Goals

**Goals:**
- Restore dependency compilation for apps that do not install Dala's optional ML deps on Elixir 1.18.
- Keep runtime behavior unchanged when optional deps are installed.
- Keep the fix consistent with existing runtime-guard patterns (`Code.ensure_loaded?/1`, `available?/0`).

**Non-Goals:**
- Making Nx/Axon/ExBurn/ExCubeCL features work without those deps (they remain optional).
- Redesigning the ML API or changing ML specs.
- Broad refactors of ML modules unrelated to the compile failure.

## Decisions

### 1) Replace optional-dep struct patterns with runtime struct guards

- Decision: Use `is_struct(value, Module)` guards / checks instead of `%Module{}` struct patterns for optional-dep structs in code paths that must compile without the module.
- Rationale: `%Nx.Tensor{}` / `%ExBurn.Model{}` expands to compile-time struct knowledge; on Elixir 1.18 this produces type-check errors for missing optional modules in the observed cases. `is_struct/2` is runtime-safe and does not require the module to be loaded at compile time.
- Alternatives considered:
  - `@compile {:no_warn_undefined, ...}` — suppresses some undefined warnings but is not the right fix for struct-pattern type errors and would hide real issues.
  - Conditional compilation (`if Code.ensure_loaded?`) — awkward for function clauses/case patterns and easy to drift.
  - Making deps required — contradicts optional-dep design.

### 2) Guard ExBurn.NifHelper calls the same way as other Burn wrappers

- Decision: Guard `nif_helper_gpu_available?/0` and `nif_helper_device_name/0` behind module/availability checks consistent with `Dala.ML.Burn`'s existing pattern, returning a safe fallback when unavailable.
- Rationale: these two functions currently call `ExBurn.NifHelper` unconditionally while neighboring wrappers guard optional ExBurn modules; this causes avoidable compile warnings and is inconsistent.
- Alternatives considered:
  - Fold into `available?/0` — `available?/0` currently checks `ExBurn`/`ExBurn.Backend`; NifHelper may have different availability semantics, so an explicit `Code.ensure_loaded?(ExBurn.NifHelper)`/safe fallback is clearer.

### 3) Audit the same error class, fix minimally

- Decision: Fix the confirmed hard-error sites first (`pipeline.ex:467`, `pipeline.ex:906`) and the reported NifHelper warnings. While there, audit nearby optional-struct patterns in the ML area for the same compile-blocking class and apply the same runtime-guard shape where needed.
- Rationale: only 2 hard errors were confirmed in the real-app compile; other `%Nx.Tensor{}` patterns compiled as warnings in this run but represent the same fragile pattern. Minimal audit reduces repeat breakage without widening scope.
- Risk: touching extra patterns could change clause ordering semantics; keep clause behavior identical.

## Risks / Trade-offs

- [Runtime guard changes match behavior incorrectly] → Preserve existing clause order and return values; add/adjust tests for the affected functions with and without tensor/model-shaped inputs where feasible.
- [More Elixir 1.18 optional-dep type errors exist outside the two confirmed lines] → Reproduce the real-app compile (`mix compile` in a project depending on dala without optional ML deps) after the fix and confirm no `error:` lines remain.
- [Suppressing warnings globally hides real regressions] → Prefer local runtime-safe patterns/guards over blanket `no_warn_undefined`.

## Migration Plan

- No migration. Ship as a patch release; consumers update the `dala` dep and recompile.
- Rollback: revert the patch.

## Open Questions

<!-- None. The blocking errors and their locations were reproduced in the real app compile. -->

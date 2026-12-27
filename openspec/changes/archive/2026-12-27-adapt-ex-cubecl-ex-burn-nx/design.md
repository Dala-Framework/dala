# Design

## Context

See `proposal.md` (Why). Dependencies in `mix.exs`/`mix.lock` are already bumped to `ex_cubecl 0.9.0`, `ex_burn 0.7.0`, Nx 1.1 and related ML libs. Dala wraps these optional deps behind runtime-guarded modules (`Dala.Gpu.Compute*`, `Dala.ML.Burn*`, `Dala.ML.Gpu.Inference`, `Dala.Media.Gpu.Processor`). Current code was written against ex_cubecl 0.4/0.8-era usage and needs alignment with the 0.9 API.

Constraints:
- Optional deps: all integration must remain runtime-guarded (`Code.ensure_loaded?` / safe calls) and must not force ML/GPU deps on core UI/runtime users.
- Keep Dala public wrapper behavior stable; prefer additive compatibility over API churn.
- No native Rust/NIF source changes in this repo; changes are Elixir-side adaptation.
- Verification is limited by local toolchain/deps availability in this environment (planning only in this workflow).

## Goals / Non-Goals

**Goals:**
- Make Dala's ex_cubecl integration compile/call-correct against ex_cubecl 0.9.0 (buffer, kernel, pipeline, submit/poll/wait, device/runtime helpers).
- Make Dala's ex_burn integration call-correct against ex_burn 0.7.0 (model/training/serving/bridge wrappers) where signatures/returns differ.
- Confirm Nx 1.1 / bumped ML-lib usage in Dala code paths is compatible; apply minimal fixes only where required.
- Keep existing wrapper semantics and call sites stable.

**Non-Goals:**
- New GPU/ML features, new model support, or new media pipeline capabilities.
- Reworking the async command protocol beyond what 0.9 supports.
- Refactoring unrelated ML modules or changing runtime defaults.

## Decisions

### 1) Fix ex_cubecl pipeline param encoding at the boundary
- **Decision**: Pass kernel params as a map to `ExCubecl.pipeline_add/5` (0.9 signature: `pipeline_id, kernel, inputs, output, params \\ %{}`) instead of `:erlang.term_to_binary(params)`.
- **Rationale**: 0.9 NIF/wrapper expects a map param payload; binary-encoded terms are an API mismatch and can fail at runtime. Map is the documented contract.
- **Where**: `Dala.Gpu.Compute.Pipeline.add_stage/3` (`:run_kernel`) and `Dala.ML.Gpu.Inference.add_stage/2` (pipeline build).
- **Alternatives**: Keep binary encoding and add a compatibility shim in Dala — rejected (wrong contract, hides the break). Wrap via `ExCubecl.Command`/`pipeline_add_struct/2` — possible later, but unnecessary for the minimal fix.

### 2) Keep buffer/kernel/submit semantics, align to 0.9 returns
- **Decision**: Preserve Dala's `Buffer` struct and `Compute` API shapes; adjust only call/return handling to match 0.9 (`buffer/3`, `read/1` return `{:ok, ...}`, `run_kernel/4` returns `{:ok, cmd_id}`/NIF result, `device_count/device_info/runtime_info` return `{:ok, ...}`).
- **Rationale**: Dala code already mostly follows this pattern; the risk is isolated mismatches, not a needed redesign.
- **Alternatives**: Rebuild wrappers around new 0.9 command structs everywhere — rejected as scope creep and higher regression risk.

### 3) Expose ex_cubecl 0.9 runtime info additively
- **Decision**: Add small pass-throughs (`runtime_info/0`, `select_runtime/1`) in `Dala.Gpu.Compute` when ExCubecl is loaded, keeping existing `device_info/device_count/available?` behavior.
- **Rationale**: 0.9 adds runtime selection; exposing it is low-risk and useful for diagnostics without breaking existing callers.
- **Alternatives**: Do not expose — acceptable, but leaves an obvious 0.9 capability inaccessible through Dala.

### 4) Treat ex_burn 0.7 as mostly source-compatible; patch only confirmed deltas
- **Decision**: Audit Dala.ML.Burn delegates against ex_burn 0.7 source and keep pass-throughs where signatures match (`Model.compile/predict/forward/compute_loss/*`, `Training.fit/train_step/compute_gradients/profile_step/evaluate/data_loader`, callbacks, serving, cubecl bridge). Change only confirmed mismatches.
- **Rationale**: Inspection shows most delegated APIs still exist with compatible signatures (e.g. Dala already adapts `evaluate` opts -> boolean). Avoids speculative rewrites.
- **Alternatives**: Rewrite Burn wrapper to mirror full 0.7 surface — rejected (not requested, higher risk).

### 5) Nx 1.1 compatibility is verified by targeted audit
- **Decision**: Check Nx-touching Dala code for 0.x-only APIs (`Nx.Serving` usage style, `Nx.Defn.global_default_options/1`, backend tuples, `Nx.BinaryBackend`, tensor helpers) and fix only concrete incompatibilities.
- **Rationale**: Nx bump is user-stated; Dala's Nx usage is narrow. Targeted audit limits churn.
- **Alternatives**: Blanket refactor of ML modules — rejected.

### 6) Media/ML-GPU integration points use defensive adaptation
- **Decision**: For `Dala.ML.Gpu.Inference` and `Dala.Media.Gpu.Processor`, keep current flow but fix the confirmed ex_cubecl 0.9 call-contract issues (params map, return-shape handling) and avoid assuming non-existent ExCubecl APIs.
- **Rationale**: These modules sit on the same ex_cubecl boundary; leaving one side unfixed reintroduces the same break.

## Risks / Trade-offs

- [ExCubecl 0.9 NIF command-string protocol is still opaque/hacky in places] → Limit changes to confirmed signature mismatches; do not invent new string command formats. Leave TODO-worthy fragility documented in tasks/notes, not widened.
- [Optional deps not fully exercised in local test env] → Rely on source/API audit against installed deps + `mix compile`/targeted tests when available; keep changes minimal and guarded.
- [Nx/Axon/Scholar/EMLX minor API drift beyond inspected call sites] → Scope audit to Dala call sites; run/record focused compile checks for touched modules during apply.
- [Behavioral differences in ExBurn 0.7 training semantics] → Do not alter training defaults; only adapt wrapper signatures/calls.

## Migration Plan

1. Update Dala wrapper modules for ex_cubecl 0.9 and ex_burn 0.7 compatibility (Elixir code only).
2. Compile/check touched modules (and run targeted tests where present) with bumped deps.
3. If a runtime-only mismatch appears, patch wrapper mapping (not native code) and recheck.
4. Rollback: revert the wrapper changes; deps were already bumped in mix files so rollback may also require restoring prior lock/mix constraints if incompatibility remains.

## Open Questions

- None that block planning. Any runtime-only NIF return-shape mismatch discovered during apply will be handled as a localized wrapper fix within the same scoped modules.

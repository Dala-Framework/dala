# Design

## Context

See `proposal.md` (Why). Dala declares Nx/Axon/Polaris/ExBurn/ExCubecl as optional deps (`mix.exs`). Several ML/GPU modules call into these deps directly (while also using runtime guards like `Code.ensure_loaded?/1` or availability helpers), so the Elixir compiler emits `module ... is not available or is yet to be defined` warnings when those modules are not loaded in the compilation context. One module (`Dala.Ml.Nx`) already uses `@compile {:nowarn_undefined, [:Nx]}` but omits `Axon`, which it also calls.

Constraints:
- Optional deps must remain optional (no new hard deps, no behavior changes).
- Suppression must be scoped so real undefined calls in unrelated modules are still reported.
- Changes are compile-time annotations only.

## Goals / Non-Goals

**Goals:**
- Eliminate the reported optional-dep undefined-module warnings for the affected Dala ML/GPU modules.
- Keep suppression minimal and local (per module, per referenced optional module).
- Make the pattern consistent across affected modules.

**Non-Goals:**
- Refactoring runtime-guard logic or converting calls to `apply/3`.
- Changing ML/GPU APIs, behavior, or dependency declarations.
- Globally disabling undefined-module warnings project-wide.
- Fixing unrelated warnings outside the reported optional-dep set.

## Decisions

### 1. Per-module `@compile {:no_warn_undefined, [...]}`

Add a `@compile {:no_warn_undefined, [...]}` attribute near the top of each affected module, listing only optional modules referenced by that module.

Rationale: this is the standard Elixir pattern for optional dependencies, matches the existing `Dala.Ml.Nx` precedent, and limits blast radius to modules that intentionally call optional deps.

Alternatives considered:
- **Global `elixirc_options: [no_warn_undefined: ...]` in `mix.exs`** — rejected; suppresses undefined warnings for the whole project and can hide real bugs.
- **`apply/3` for every optional call** — rejected; invasive, loses compile-time arity checks when deps are present, and changes code shape with no runtime benefit.
- **`Code.ensure_loaded?` guards around every call** — rejected; does not reliably suppress compile-time undefined warnings and would clutter code.

### 2. Exact per-file optional-module lists

Each module lists only the modules it references. Expected mapping (from the reported log):

| File | Suppress |
|---|---|
| `lib/dala/ml.ex` | `Nx` |
| `lib/dala/ml/nx.ex` | `Nx, Axon` (normalize existing attr) |
| `lib/dala/ml/inference.ex` | `Axon, Nx` |
| `lib/dala/ml/training.ex` | `Axon, Axon.Loop, Axon.Losses, Polaris.Optimizers, Nx` |
| `lib/dala/ml/pipeline.ex` | `Axon, Nx` |
| `lib/dala/ml/debug.ex` | `Axon, Nx` |
| `lib/dala/ml/emlx.ex` | `Nx` |
| `lib/dala/ml/dataset.ex` | `Nx` |
| `lib/dala/ml/preprocess.ex` | `Nx` |
| `lib/dala/ml/vision.ex` | `Axon, Nx` |
| `lib/dala/ml/text.ex` | `Axon, Nx` |
| `lib/dala/ml/text/vocabulary.ex` | `Nx` |
| `lib/dala/ml/unstructured.ex` | `Axon` |
| `lib/dala/ml/unstructured/encoder.ex` | `Nx` |
| `lib/dala/ml/burn.ex` | `ExBurn, ExBurn.BurnBridge, ExBurn.CubeclBridge, ExBurn.Defn.Compiler, ExBurn.Error, ExBurn.Model, ExBurn.NifHelper, ExBurn.Serving, ExBurn.Tensor, ExBurn.Training, Nx.Defn` |
| `lib/dala/ml/burn/training.ex` | `ExBurn.Training, ExBurn.Training.CheckpointCallback, ExBurn.Training.EarlyStoppingCallback, ExBurn.Training.HistoryCallback, ExBurn.Training.LoggingCallback, ExBurn.Training.ReduceLROnPlateauCallback, ExBurn.Training.WarmupCallback` |
| `lib/dala/ml/burn/serving.ex` | `ExBurn.Serving` |
| `lib/dala/ml/gpu/inference.ex` | `ExCubecl, Nx` |
| `lib/dala/gpu/compute.ex` | `ExCubecl, Nx` |
| `lib/dala/gpu/compute/buffer.ex` | `ExCubecl` |
| `lib/dala/gpu/compute/kernel.ex` | `ExCubecl` |
| `lib/dala/gpu/compute/pipeline.ex` | `ExCubecl` |
| `lib/dala/media/gpu/processor.ex` | `ExCubecl, ExCubecl.Audio, ExCubecl.Filter, ExCubecl.Media, ExCubecl.Transcode, ExCubecl.Video` |

Rationale: minimal, auditable suppression. If a file later calls a new optional module, the compiler will warn again (desired signal).

### 3. Keep runtime guards unchanged

Existing `Code.ensure_loaded?`/availability checks and `UndefinedFunctionError` rescue paths remain. The annotation only affects compile-time diagnostics.

## Risks / Trade-offs

- [A real undefined call to a listed optional module is also suppressed] → Limit lists to the known optional dep modules per file; keep non-optional modules out of the list; rely on normal tests/compilation for real regressions.
- [New optional-module call added later without updating list] → Compiler warning returns, which is the right prompt to update the list.
- [`cannot infer signatures from :complex/:ex_burn/:nx` may be a separate Elixir 1.18 type-inference warning] → Confirm during implementation by recompiling; if it persists, address with a targeted follow-up (e.g. ensuring modules are loaded in the compile context) rather than broad warning suppression.
- [Module lists drift from actual usage] → Keep lists small and colocated with the file; easy to verify by recompiling.

## Migration Plan

- No migration. Change is source-only compile annotation.
- Rollback: revert the annotation lines.

## Open Questions

<!-- None. -->

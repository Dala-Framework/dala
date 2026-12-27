# Proposal

## Why

The render path is split across `Dala.Renderer` (thin facade) and `Dala.Ui.Renderer` (755-line implementation) with duplicated moduledocs and overlapping API surface, while `Dala.Screen.Screen` owns the render/skip decision. This makes the binary protocol/encoding/render responsibilities hard to locate and raises the cost of safe changes to the hot render path.

## What Changes

- Consolidate the render module boundary so there is one authoritative renderer module/API for tree encoding, full render, fast render, and patch rendering; keep the other name as a compatibility shim only if needed.
- Split the monolithic renderer implementation into focused internal modules (protocol/constants, theme/token resolution, tree/patch encoding, render dispatch) without changing the binary format or NIF contract.
- Clarify the `Dala.Screen.Screen` render contract (when renders are skipped, when patches vs full render are used, how `changed`/`last_tree` interact) and align call sites with the consolidated API.
- Remove duplicated docs and dead/overlapping entry points exposed by the facade split.
- Add/adjust tests around the extracted boundaries to lock in current behavior (binary frame shape, token resolution, patch-vs-full render selection).

## Capabilities

### New Capabilities

<!-- None. This is a behavior-preserving internal refactor; no new spec-level capability. -->

### Modified Capabilities

<!-- None. No spec-level requirement changes (skip_specs: true in .openspec.yaml). -->

## Impact

- Affected code: `lib/dala/renderer.ex`, `lib/dala/ui/renderer.ex`, `lib/dala/screen/screen.ex`, `lib/dala/ui/screen.ex` (if present/used), render-related helpers under `lib/dala/` and `lib/dala/ui/`, and any call sites referencing `Dala.Renderer`/`Dala.Ui.Renderer`.
- APIs: public module names/functions may be deprecated in favor of one canonical module; compatibility shims must preserve existing behavior for in-repo callers.
- Dependencies/systems: NIF boundary (`Dala.Platform.Native.set_root_binary/1`, patch apply path), binary protocol v3 format, and render/diff integration (`Dala.Diff`, `Dala.Node`).
- Risk: render-path regressions are user-visible (blank/stale UI). Mitigations are behavior-locking tests and no protocol/NIF signature changes.

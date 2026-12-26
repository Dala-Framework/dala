# Design

## Context

The render hot path is implemented in `lib/dala/ui/renderer.ex` (`Dala.Ui.Renderer`, ~755 LOC) and wrapped by `lib/dala/renderer.ex` (`Dala.Renderer`) which delegates most calls but duplicates the long moduledoc and API shape. `Dala.Screen.Screen` (`lib/dala/screen/screen.ex`) decides when to render/skip and holds `last_tree`/`changed` state; it and other modules (`Dala.App`, `Dala.List`, `Dala.Ui.Style`, `Dala.Theme`, widgets) reference `Dala.Ui.Renderer` directly. The binary protocol is v3 (`guides/render_engine.md`, AGENTS rule #11). See `proposal.md` for motivation.

Constraints:
- Behavior-preserving refactor only (no binary format, NIF signature, or render-semantics changes).
- iOS/Android native sides expect the existing v3 frame/patch encoding.
- `Dala.Socket.assign/3` change tracking and `Dala.Screen` skip logic are correctness-sensitive (AGENTS #12/#13).

## Goals / Non-Goals

**Goals:**
- One clear canonical implementation boundary for rendering/encoding, with a thin compatibility facade for the other module name.
- Internal separation by responsibility (protocol/constants, prop/token resolution, encoding, dispatch) to make future protocol/render fixes local.
- Explicit, tested contract for full render vs fast render vs patch render selection and for Screen skip behavior.
- Remove duplicated moduledocs/API drift between `Dala.Renderer` and `Dala.Ui.Renderer`.

**Non-Goals:**
- Changing binary protocol v3, patch opcodes, or NIF function names/signatures.
- Changing visual output, component defaults semantics, or event encoding semantics.
- Reworking `Dala.Diff` algorithms or the `Dala.Node` identity model (covered only by call-site adaptation if needed).
- Renaming public modules beyond adding/keeping a compatibility shim.

## Decisions

### 1. Canonical implementation: `Dala.Ui.Renderer`, stable facade: `Dala.Renderer`
- **Decision:** Keep `Dala.Ui.Renderer` as the implementation namespace because in-repo callers already use it; keep `Dala.Renderer` as a stable public facade (as referenced by AGENTS/guides) that delegates to `Dala.Ui.Renderer`. Remove duplicated moduledoc by making facade docs short and pointing to the implementation/canonical guide.
- **Rationale:** Minimizes churn and risk across existing call sites while preserving both entry points.
- **Alternatives:** (A) Move implementation to `Dala.Renderer` and shim `Dala.Ui.Renderer` — aligns names but touches many references and risks import/alias regressions. (B) Delete one module — breaking, unnecessary.

### 2. Split implementation by responsibility, not by public API
- **Decision:** Extract internal modules under `Dala.Ui.Renderer.*` (e.g. `Protocol`/constants, `ThemeResolver`/token+default resolution, `Encoder` for tree/frame/patch encoding, `Dispatch` or keep orchestration in `Dala.Ui.Renderer`). `Dala.Ui.Renderer` retains the public functions used today and delegates internally.
- **Rationale:** Makes the 755-line module navigable and testable without changing callers.
- **Alternatives:** (A) Leave monolith and only dedupe docs — does not address maintainability. (B) New top-level modules — adds namespace noise; `Dala.Ui.Renderer.*` keeps scope obvious.

### 3. Preserve NIF/protocol contract with characterization tests
- **Decision:** Before/while extracting, add tests that assert encoded binary output/patch selection for representative trees (basic node, styled node, patch frame, set_text/register_string/event). Treat these as behavior locks.
- **Rationale:** Render regressions are high impact and easy to introduce during extraction.
- **Alternatives:** Snapshot-only manual verification — not reliable for a hot path.

### 4. Make Screen render decision explicit but unchanged
- **Decision:** Keep `Dala.Screen.Screen` as owner of "should render?" (changed/navigation/force cases) but extract/rename helpers so the contract is obvious (`render_mode`, `last_tree`, `changed` clearing). No semantic change to when skip happens.
- **Rationale:** AGENTS #12 relies on this behavior; refactor should clarify, not redefine.
- **Alternatives:** Move skip decision into renderer — couples renderer to socket state and widens API.

## Risks / Trade-offs

- [Render regression / blank UI] → Characterization tests for encoding and patch selection; keep NIF signatures and protocol constants identical; no semantic changes in same PR as structure moves.
- [Hidden call sites to `Dala.Ui.Renderer` internals] → Repo-wide grep for `Dala.Ui.Renderer` and `Dala.Renderer` before/after; keep shim functions.
- [Accidental behavior change in token/default resolution] → Extract pure functions first and test them directly with existing theme fixtures.
- [Over-splitting into too many modules] → Limit to 3-4 internal modules with clear ownership; avoid new abstractions beyond extraction.

## Migration Plan

1. Add/strengthen characterization tests for current renderer behavior (green baseline).
2. Extract internal modules and delegate from `Dala.Ui.Renderer`; keep `Dala.Renderer` facade.
3. Update moduledocs/cross-references to point to canonical module and `guides/render_engine.md`.
4. Run `mix test`, `mix format`, `mix credo --strict` (and any renderer-focused tests).
5. Rollback: revert the refactor commit(s); no data migration or wire-format migration involved.

## Open Questions

- None blocking. (If a caller outside this repo depends on undocumented `Dala.Ui.Renderer` internals, the shim/delegate approach preserves public functions; internal-module paths are not promised as public API.)

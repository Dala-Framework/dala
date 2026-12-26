# Design

## Context

The project already enforces formatting/credo expectations in AGENTS (`mix format && mix credo --strict` before commit) and includes credo/dialyxir deps in `mix.exs`. The codebase has multiple large/complex modules and some naming/namespace drift. This change defines a bounded, behavior-preserving hardening pass that can run independently or alongside structural refactors. See `proposal.md` for motivation.

Constraints:
- No user-facing behavior changes.
- Avoid mixing mechanical cleanup with semantic refactors.
- Keep changes reviewable (small, scoped tasks).

## Goals / Non-Goals

**Goals:**
- Establish measurable quality gates for the pass: format, credo strict, tests.
- Remove provable dead code and unused artifacts surfaced by tooling.
- Improve consistency of error handling/logging in touched runtime paths.
- Add regression tests for any behavior-adjacent cleanup.

**Non-Goals:**
- Large module splits or architecture redesign (handled by the dedicated refactor changes).
- Dialyzer-clean guarantee unless explicitly added as a follow-up task during apply.
- Native (Swift/Kotlin/Rust) refactors except tiny comment/docs alignment if directly referenced.

## Decisions

### 1. Tooling gates define "done"
- **Decision:** Treat `mix format --check-formatted` (or `mix format` + no diff), `mix credo --strict`, and `mix test` as the primary acceptance gates for this change.
- **Rationale:** Matches AGENTS and gives objective completion criteria.
- **Alternatives:** Ad-hoc cleanup without gates — not verifiable.

### 2. Small, evidence-based cleanups
- **Decision:** Prioritize issues reported by compiler/credo and obvious dead-code/duplication hotspots; each cleanup must have a verification (test or command).
- **Rationale:** Minimizes risk and avoids subjective churn.
- **Alternatives:** Repo-wide style rewrite — noisy and risky.

### 3. No silent error swallowing in touched code
- **Decision:** When touching runtime paths, prefer explicit error returns/logging consistent with surrounding contracts; do not introduce silent rescue/catch-all behavior.
- **Rationale:** Aligns with AGENTS rule #2 and debugging ergonomics.
- **Alternatives:** Leave inconsistent patterns — keeps hidden failure modes.

### 4. Coordinate with structural refactors
- **Decision:** Prefer applying this pass to areas not being actively split by other refactor changes, or rebase/limit scope to avoid conflicts.
- **Rationale:** Reduces merge/conflict churn.

## Risks / Trade-offs

- [Behavior change disguised as cleanup] → Require tests/verification per task; avoid semantic edits.
- [Churn/conflicts with other refactor proposals] → Scope to hotspots and tooling findings; coordinate sequencing.
- [Credo issues requiring larger redesign] → Record as follow-up in tasks rather than forcing risky changes.

## Migration Plan

1. Run baseline checks and capture current findings (`mix format`, `mix credo --strict`, `mix test`).
2. Fix issues in small batches by area, adding tests where needed.
3. Re-run gates after each batch.
4. Rollback by reverting individual cleanup commits.

## Open Questions

- Should Dialyzer (`mix dialyzer`) be a required gate for this change, or tracked as a follow-up? (Default assumption: not required unless already clean/fast in this environment; confirm during apply.)

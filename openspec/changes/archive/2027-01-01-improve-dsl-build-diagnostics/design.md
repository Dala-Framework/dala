# Design

## Context

Dala DSL screens are validated in several places: macro/parse-time raises in `lib/dala/spark/dsl.ex`, compile-time verification in `lib/dala/spark/dsl_compile_hook.ex`, shared validation/reporting in `lib/dala/spark/dsl_verifier.ex`, and project scanning in `lib/mix/tasks/dala.verify.ex`. The verification rules already cover common authoring mistakes (see proposal and `ui-screen-dsl` delta spec), but the diagnostic shape is inconsistent and loses context, especially for nested components and compile-hook errors.

Constraints:
- Compile/build behavior must remain strict for DSL errors (broken screens fail the build).
- Scope is developer-facing diagnostics for compile + `mix dala.verify --dsl` only; no runtime render/wire behavior changes.
- Existing verifier consumers should remain compatible (additive warning-map fields are acceptable).

## Goals / Non-Goals

**Goals:**
- Produce one consistent diagnostic model for DSL build/verification issues (severity, module/screen, file/line, component path, offending value, fix hint).
- Make nested DSL failures traceable by including a component breadcrumb/path.
- Make `mix dala.verify --dsl` output easy to scan and actionable, aligned with compile-time messages.
- Keep existing checks and strict-failure semantics intact.

**Non-Goals:**
- Changing DSL syntax, component props, runtime event/render behavior, or native protocol.
- Adding new verification rules beyond what is needed to report existing checks clearly.
- Redesigning runtime `Dala.Test`/dev logging flows (except not regressing them).

## Decisions

### 1. Add a shared diagnostic envelope in `DslVerifier`
- **Decision:** Extend verifier warnings/maps with additive fields (e.g. `file`, `screen`, `path`, `hint`, `details/construct`) while keeping existing keys (`type`, `module`, `line`, `message`) for compatibility.
- **Rationale:** `DslVerifier` is already the shared validation engine; a shared envelope lets the compile hook and Mix task render the same facts without duplicating logic.
- **Alternatives:** (a) format strings only at each call site — rejected because context would drift; (b) introduce a new public struct/module API — unnecessary for this scope.

### 2. Track component breadcrumbs during entity verification
- **Decision:** Thread a path/context argument through entity/prop verification (screen root -> container/child indexes or names) and attach it to nested diagnostics.
- **Rationale:** The reported pain is "what happened / where in the screen"; tree position is the missing information. The verifier already walks entities recursively.
- **Alternatives:** only include top-level line numbers — insufficient for repeated nested components.

### 3. Make compile-hook output severity-correct and single-sourced
- **Decision:** Have `DslCompileHook` render diagnostics via the shared formatter/envelope: emit `warning:` for warnings and `error:` for errors, include file:line and context, then raise `CompileError` for error-level issues as today.
- **Rationale:** Current hook prints `warning:` before raising errors, which is misleading. A single rendering path prevents compile and verify drift.
- **Alternatives:** keep manual `IO.write` strings per branch — rejected as fragile.

### 4. Normalize macro/parse-time `CompileError` messages
- **Decision:** Route DSL macro/parse errors through a small helper that composes consistent messages (screen/module, offending construct/value, expected form, suggestion) while preserving `file`/`line` in the raised `CompileError`.
- **Rationale:** Parse-time errors happen before verifier reporting; users should see the same diagnostic style.
- **Alternatives:** leave macro errors unchanged — would leave a visible inconsistency in the "build-time" experience.

### 5. Improve `mix dala.verify --dsl` presentation, not semantics
- **Decision:** Keep the task's scan/exit behavior, but print file:line, screen/module, path, and fix hint per issue; group/sort for readability; keep summary counts aligned.
- **Rationale:** The task is the explicit verification surface named in scope; it should expose the same actionable details.
- **Alternatives:** JSON-only/machine format — not requested and not needed for this UX fix.

## Risks / Trade-offs

- [Changed diagnostic text breaks tests asserting exact strings] → Update affected tests to assert key facts (severity, location, path, hint) or new canonical strings; add focused tests for representative cases.
- [Extra context fields bloat messages] → Keep one-line primary message + compact location/path/hint lines; avoid dumping full ASTs.
- [Handler/location info may be unavailable in some compile phases] → Report "unknown line/location" explicitly only when missing; never guess file/line.
- [Compile-hook and verifier drift again] → Centralize formatting in `DslVerifier` (or one helper used by both) and cover with tests.

## Migration Plan

- No data/config migration. Ship as normal code change.
- Rollback is a standard revert of the diagnostic changes; no persisted state or protocol compatibility concerns.

## Open Questions

<!-- None. The selected scope (compile + `mix dala.verify --dsl`) and existing strict-build semantics are sufficient to implement. -->

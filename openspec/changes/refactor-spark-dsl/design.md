# Design

## Context

`Dala.Spark.Dsl` (`lib/dala/spark/dsl.ex`) defines the Spark extension, attribute/screen sections, entities, macros, and registers transformers/verifiers. Render AST generation lives in `Dala.Spark.Transformers.Render` (610 LOC) with @ref/compute/conditional/list expansion logic; verification lives in `Dala.Spark.DslVerifier` (660 LOC) plus compile hooks. `Dala.Ui.Component` is the source of truth for component metadata. See `proposal.md` for motivation.

Constraints:
- No DSL syntax/semantic changes for existing screens (AGENTS #16).
- Compile-time warnings/errors must remain meaningful (unknown prop/component, handler mismatch).
- Behavior-preserving: generated `render/1` and mount/pubsub behavior must stay the same.

## Goals / Non-Goals

**Goals:**
- Separate extension definition from render-codegen and verification logic.
- Make render transformer internals (ref parsing, prop/child AST building, control-flow expansion) testable units.
- Consolidate validation rules so compile-time and runtime verification do not drift.
- Preserve existing DSL entry points and generated behavior.

**Non-Goals:**
- New DSL features or syntax changes.
- Changing component registry semantics.
- Rewriting Spark integration or replacing Spark.

## Decisions

### 1. Keep `Dala.Spark.Dsl` as entry point; extract internals
- **Decision:** Keep `Dala.Spark.Dsl` as the public extension/`use` entry point, but move helper functions (entity lookup/building, macro helpers, shared AST utilities) into focused modules under `Dala.Spark.Dsl.*` or `Dala.Spark.Transformers.*`.
- **Rationale:** Avoids breaking `use Dala.Spark.Dsl` while reducing file size/complexity.
- **Alternatives:** Split into multiple public DSL modules — breaking/confusing.

### 2. Split render transformer by concern
- **Decision:** Break `Dala.Spark.Transformers.Render` into small pure helpers/modules for: @ref interpolation, compute/expr normalization, prop AST generation, child/list/conditional expansion, and final render function emission.
- **Rationale:** The transformer mixes parsing and codegen; isolated helpers are easier to test.
- **Alternatives:** Leave as one file with comments — still hard to change safely.

### 3. Single verification rule set
- **Decision:** Make `Dala.Spark.DslVerifier` the canonical rule engine; extension verifier/compile hook call into it (or shared rule functions) rather than maintaining parallel checks.
- **Rationale:** Prevents warning drift and duplicate bug fixes.
- **Alternatives:** Keep both paths independent — current drift risk remains.

### 4. Characterization tests for DSL semantics
- **Decision:** Add/expand tests that compile/example modules (or invoke transformers/verifier) to assert generated render output and warning cases.
- **Rationale:** DSL regressions are compile-time and easy to miss.

## Risks / Trade-offs

- [Compile-time breakage] → Keep public macros/transformer registration identical; test representative DSL modules.
- [Changed warning text/shape] → Assert key warning types/messages only where stable; prefer structural assertions.
- [Spark internals coupling] → Limit refactor to our code; do not depend on undocumented Spark APIs.

## Migration Plan

1. Add/strengthen DSL characterization tests (render output + verifier warnings).
2. Extract pure helpers from render transformer and verifier; wire existing entry points.
3. Consolidate verifier paths and keep compile hook behavior.
4. Run `mix format`, `mix credo --strict`, `mix test` (including DSL tests).
5. Rollback by reverting commits; no runtime migration.

## Open Questions

- None blocking. (If a warning message is currently depended on by tests, preserve it or update tests in the same refactor.)

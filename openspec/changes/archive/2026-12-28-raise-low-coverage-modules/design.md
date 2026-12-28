# Design

## Context

See `proposal.md` for motivation. The codebase currently reports 0% (or very low) coverage for the listed modules across several surfaces: dev-only designer (`lib/dala/designer*`), GPU/media/hardware/platform adapters with native/NIF boundaries, onboarding helpers, storage/platform wrappers, permissions/wakelock, and many Spark-generated DSL option/entity modules under `lib/dala/spark/dsl/**`. Tests run in host ExUnit (`mix test --cover`) without iOS/Android devices; native-dependent modules must be exercised through their Elixir APIs with mocked boundaries.

No spec deltas (skip_specs: true) because runtime behavior is unchanged.

## Goals / Non-Goals

**Goals:**
- Raise overall reported line coverage to >80% in one change.
- Use deterministic tests that run in normal CI/host `mix test`.
- Cover success, error, and edge branches of public APIs.
- Keep production code unchanged except minimal test seams where unavoidable.

**Non-Goals:**
- No new runtime features, protocol changes, or native behavior changes.
- No on-device/onboarding end-to-end automation (existing `:onboarding` tag remains opt-in).
- No refactor of module architecture beyond tiny testability hooks.
- Per-module >80% is not required; overall >80% is the target.

## Decisions

### 1. Group tests by surface and use boundary-appropriate doubles
- **Designer/LiveView (`Dala.Designer.*`)**: test pure render/codegen/example helpers directly; test LiveView/Layout with `Phoenix.LiveViewTest` or lightweight rendered HTML assertions where available. *Alternative:* browser/e2e tests — rejected (heavy, nondeterministic).
- **Platform/hardware/media/GPU wrappers**: mock `Dala.Platform.Native` / NIF-facing module via process dictionary/Mox-style adapter or by passing injectable module argument where already supported; otherwise test argument normalization, dispatch, and error mapping with stub modules. *Alternative:* real NIF/device tests — rejected (not available on host).
- **Onboarding (`DeviceManager`, `FailureInjector`, `Shell`, `Workspace`)**: use temp dirs and injected command runners/process stubs; avoid real `adb`/`xcrun` by asserting command construction and parsing with fake executables/scripts in tmp PATH. *Alternative:* only smoke tests — rejected (won't reach 80%).
- **Spark-generated DSL option/entity modules**: exercise generated structs (`__struct__/0`), Spark option schema functions, and entity builders through `Dala.Spark.Dsl`/component registry reflection; add a table-driven test that enumerates listed generated modules and asserts expected schema/field behavior. *Alternative:* exclude from coverage — rejected (user requested these modules).

### 2. Prefer public API tests; add seams only when required
Use existing public functions and module attributes first. If a module hardcodes an external command/NIF with no branch reachability, add a small optional injected dependency (defaulting to current behavior) to enable deterministic branch coverage. *Alternative:* `:meck` broadly — rejected unless needed (harder to maintain, global state).

### 3. Measure with targeted cover runs, then full cover
Use `mix test --cover` plus module-filtered cover reports during development (`mix test test/dala/... --cover`) and confirm overall coverage >80% in final run. Record any module whose coverage tool reports generated code differently as a task note with evidence.

## Risks / Trade-offs

- [Generated modules inflate scope] → Table-driven/generated reflection tests cover many modules with little code; split work by family.
- [Native wrappers have thin branches] → Use stubbed return/error tuples and direct function calls to hit both success/error paths.
- [Designer LiveView needs Phoenix test deps/config] → Reuse existing test support/config; fall back to rendering function/component tests if LiveView harness unavailable.
- [Onboarding modules shell out] → Fake executables in temp PATH and temp workspace dirs avoid host side effects.
- [Coverage metric differs per tool/run] → Use `mix test --cover` as source of truth and capture per-module percentages in task verification.

## Migration Plan

1. Add test-support helpers/fake command fixtures.
2. Land tests by module group (designer, platform/hardware/media/GPU, onboarding, Spark-generated DSL modules).
3. Run `mix test --cover` and close remaining uncovered branches until overall coverage >80%.
4. Run `mix format`, `mix credo --strict`, `mix test`.

Rollback: revert test/helper commits; no data/runtime migration.

## Open Questions

- Spark-generated option/entity modules: if `mix test --cover` attributes lines to generated modules differently than expected, confirm acceptance using module-level cover output captured in the implementation PR/notes (assumed acceptable per user default).

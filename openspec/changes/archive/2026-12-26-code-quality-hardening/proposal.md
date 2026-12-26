# Proposal

## Why

The codebase has grown to ~34k LOC across runtime, UI, DSL, plugin, media, and ML surfaces, with some duplication and consistency drift (e.g. split module namespaces, large modules, uneven error-handling/docs patterns). A defined quality-hardening pass will reduce regression risk and make the structural refactors safer.

## What Changes

- Define and execute a behavior-preserving quality pass with explicit acceptance criteria: `mix format` clean, `mix credo --strict` clean (or documented/justified exceptions), and `mix test` passing.
- Remove dead code/unreachable branches and unused aliases/imports/functions identified by compiler/credo, where safe.
- Normalize error-handling and logging boundaries in touched runtime modules (no silent swallowing of unexpected errors; consistent `{:ok,_}/{:error,_}` contracts where already established).
- Reduce small duplication hotspots (helper extraction only when clearly shared) and align naming/docs where they currently conflict (for example module responsibility notes around renderer/screen naming).
- Add/adjust tests when cleanup touches behavior-adjacent branches (error paths, nil/empty cases) to prevent regressions.

## Capabilities

### New Capabilities

<!-- None. Behavior-preserving hardening; no new spec-level capability. -->

### Modified Capabilities

<!-- None. No spec-level requirement changes (skip_specs: true in .openspec.yaml). -->

## Impact

- Affected code: cross-cutting `lib/dala/**` and related tests; exact files selected by credo/compiler warnings and identified hotspots.
- APIs: no intentional public API changes; any internal cleanup must keep existing call sites working.
- Dependencies/systems: dev/test tooling (`credo`, formatter, ExUnit); no new runtime deps.
- Risk: “cleanup” accidentally changing behavior. Mitigation: small commits/tasks, tests for touched branches, and no semantic changes bundled with mechanical cleanup.

**Assumption (to confirm during apply):** this pass is scoped to measurable repo checks (`format`, `credo --strict`, `test`) and targeted safe cleanups; it does not include broad API redesign (covered by the other refactor changes).

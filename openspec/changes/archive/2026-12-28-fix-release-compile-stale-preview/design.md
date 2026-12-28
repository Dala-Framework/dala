# Design

## Context

See `proposal.md` for motivation. Current state discovered while planning:

- `dala` 0.12.0's Hex tarball (`deps/dala/hex_metadata.config`) includes `lib/dala_preview/server/design.ex` and `lib/dala_preview/server/live/design_live.ex`.
- `design_live.ex` starts with `use Phoenix.LiveView, layout: {DalaPreview.Server.Layouts, :app}`, but `phoenix_live_view` is a `only: [:dev, :test]` dependency in `dala/mix.exs`; consumers never receive it, so compiling `dala` as a dependency aborts.
- The supported designer/preview implementation lives under `dev_tools/dala/preview/**` (`Dala.Designer.*`), compiled only by `elixirc_paths/1` in `:dev`/`:test`, and `dev_tools` is not listed in the `package/0` files.
- `lib/dala_preview/**` was already deleted from the working tree and staged for deletion, but the deletion was not committed before the 0.12.0 release was packaged, and no automated check guards packaged `lib/` sources from referencing dev/test-only dependencies.
- `dala_new` generates Hex projects with `{:dala, "~> 0.12.0"}`; `mix dala.install` loads/runs against that dependency and triggers the compile failure.

## Goals / Non-Goals

**Goals:**
- Eliminate the stale `lib/dala_preview` modules from tracked sources and the Hex package.
- Make the Hex package resilient to stale on-disk dev files at package time.
- Add an automated guard against dev/test-only dependencies leaking into packaged runtime sources.
- Publish a fixed patch release and make fresh `mix dala.new` projects resolve/target it.

**Non-Goals:**
- Moving the supported `Dala.Designer` LiveView tooling into the runtime package or making it available in production apps.
- Changing the dev designer feature set, `dev_tools` behavior, or runtime public APIs.
- Reworking the user's existing locked project; migration covers `mix deps.update dala`.
- Yanking 0.12.0 automatically (a Hex maintainer action; optional follow-up).

## Decisions

### 1. Delete `lib/dala_preview/**` instead of guarding or adding LiveView as a dependency
**Decision:** Commit removal of both stale modules. Keep the supported designer exclusively under `dev_tools/`.
**Rationale:** `DalaPreview.*` is an abandoned prototype with no current callers (the replacement is `Dala.Designer.*` in `dev_tools/`); guarding it with `Code.ensure_loaded?(Phoenix.LiveView)` would still ship dead modules and silently hide missing-module bugs. Adding `phoenix_live_view` as an optional/runtime dependency would unnecessarily drag Phoenix LiveView into the mobile runtime and still not guarantee availability in consumers.
**Alternative:** Guard with `if Code.ensure_loaded?(Phoenix.LiveView) do` (the pattern used in `dala_dev`'s optional LiveView modules) — rejected because these specific modules are dead code and removal is the true fix.

### 2. Harden `package/0` against stale on-disk dev files
**Decision:** Add `exclude_patterns` to `dala`'s `package/0` excluding `lib/dala_preview/**` (and dev-only paths such as `dev_tools/**` even though they are not in `files`) in addition to deleting the files.
**Rationale:** Per `AGENTS.md`, `mix hex.build` packages files on disk, not just git-tracked files; a stale or untracked dev-prototype directory could otherwise be reintroduced into a future tarball. Explicit excludes protect packaging even if the working tree regresses.
**Alternative:** Rely only on git/disk deletion — rejected because the 0.12.0 incident itself shows a deletion can miss a release cut.

### 3. Add a packaging regression test against dev/test-only dependency references
**Decision:** Add a test under `test/dala/` (e.g., `release_packaging_test.exs`) that verifies:
- `lib/dala_preview` does not exist and packaged source paths contain no `dev_tools` or stale preview modules;
- shipped `lib/**/*.ex` files do not reference modules from dev/test-only dependencies such as `Phoenix.LiveView` (parse AST/source rather than relying on the test env's code path);
- `package/0` excludes dev-only paths as defense in depth.
**Rationale:** Unit tests run in `:test` where `phoenix_live_view` is available, so the normal compile cannot catch this class of failure; asserting packaging/source invariants directly catches it before release.
**Alternative:** Rely solely on onboarding integration tests hitting Hex — rejected because those are tagged `:onboarding`, excluded by default, and depend on network/published packages. Onboarding coverage is still extended to exercise the published release end-to-end.

### 4. Patch release + generator pin
**Decision:** Bump `dala` to `0.12.1`, add a `CHANGELOG.md` Fixed entry, build and inspect the Hex package (confirming no `lib/dala_preview`), then publish `0.12.1`. In `dala_new`, update `@dala_version` from `0.12.0` to `0.12.1` (and publish the updated `dala_new` archive), so newly generated projects target the fixed release.
**Rationale:** The published 0.12.0 artifact cannot be repaired in place; a patch release is required. `~> 0.12.0` also admits `0.12.1`, but updating the generator pin makes the intended fixed minimum explicit and updates generator expectations.
**Alternative:** Publish 0.12.1 without touching `dala_new` — rejected because fresh generator output would still name 0.12.0 and could resolve the broken release if a lock exists.

## Risks / Trade-offs

- **Existing projects locked to `dala` 0.12.0 keep failing** → document `mix deps.update dala` (or `mix deps.get` after updating the requirement) in `guides/troubleshooting.md` / changelog; optionally yank 0.12.0 on Hex so resolution cannot pick it.
- **Coarse AST/text scan may miss a future dev-only dependency with a different namespace** → keep the check focused on known dev-only dependencies plus package exclusion assertions; extend the list when new dev/test deps are added.
- **Cross-repo timing**: publishing `dala` 0.12.1 before `dala_new` points at it is harmless (`~> 0.12.0` resolves 0.12.1); publishing `dala_new` before `dala` 0.12.1 would target an unavailable version → release `dala` 0.12.1 first, then update/publish `dala_new`.
- **Onboarding test hitting Hex depends on propagation delay after publish** → keep the Hex-specific onboarding test tagged `:onboarding` and run it after Hex release availability; the local packaging regression test remains the fast gate.

## Migration Plan

1. Commit deletion of `lib/dala_preview/**`; update `mix.exs` package excludes and version to `0.12.1`; add `CHANGELOG.md` Fixed entry and troubleshooting note.
2. Add the packaging regression test and run `mix format && mix credo --strict` plus the focused/full test suite; run `mix hex.build` and verify the tarball/package list contains no `lib/dala_preview` or dev-only files.
3. Publish `dala` 0.12.1 to Hex; optionally yank 0.12.0 (maintainer decision).
4. Update `dala_new` `@dala_version` to `0.12.1`, adjust generator tests/expectations, publish updated `dala_new` archive, and run/refresh the onboarding Stage 3 test against a fresh Hex project (`mix dala.new` → `mix dala.install`) to confirm no LiveView compile error.
5. Users on existing projects: run `mix deps.update dala` (or change the dependency requirement) to move from 0.12.0 to 0.12.1.
6. Rollback: revert the version bump/generator pin if needed; 0.12.0 should not be relied on since it cannot compile for consumers. Re-publishing a corrected build is the forward fix.

## Open Questions

- Whether to yank `dala` 0.12.0 from Hex immediately after publishing 0.12.1 (maintainer release decision; does not change code tasks).

# Tasks

## 1. Remove stale preview modules and guard packaging

- [x] 1.1 Commit the removal of `lib/dala_preview/server/design.ex` and `lib/dala_preview/server/live/design_live.ex` so neither is tracked or present on disk; verify `git ls-files 'lib/dala_preview/**'` is empty and the directory does not exist.
- [x] 1.2 Update `mix.exs` `package/0` to exclude `lib/dala_preview/**` and `dev_tools/**` via `exclude_patterns` as defense against stale on-disk files; verify `mix.exs` loads and `Mix.Project.config()[:package][:exclude_patterns]` contains the patterns.
- [x] 1.3 Add `test/dala/release_packaging_test.exs` asserting the package file configuration excludes dev-only paths, `lib/dala_preview` is absent, and shipped `lib/**/*.ex` sources contain no references to dev/test-only dependencies such as `Phoenix.LiveView`; verify the test passes and fails when a temporary stale reference is introduced.
- [x] 1.4 Add the `0.12.1` Fixed entry to `CHANGELOG.md` and troubleshooting guidance to upgrade locked projects with `mix deps.update dala`; verify the changelog names the `Phoenix.LiveView` compile error and the remediation command.

## 2. Release dala 0.12.1

- [x] 2.1 Bump `mix.exs` version to `0.12.1`; verify `mix format --check-formatted`, `mix credo --strict`, and the packaging test pass.
- [x] 2.2 Build the release tarball with `mix hex.build` (confirm no stale `lib/dala_preview` files exist on disk first) and inspect the package contents; verify no `lib/dala_preview/**` or `dev_tools/**` entries are present.
- [x] 2.3 Publish `dala 0.12.1` to Hex; verify `mix hex.info dala` lists `0.12.1`.
- [x] 2.4 Decide whether to yank `0.12.0`; if approved, run `mix hex.yank dala 0.12.0` and verify resolution cannot select `0.12.0`.

## 3. Update dala_new and fresh-project install verification

- [x] 3.1 Update `dala_new/lib/dala_new/project_generator.ex` `@dala_version` from `0.12.0` to `0.12.1` and adjust generator test expectations; verify `mix test` in `dala_new` passes and generated `mix.exs` contains `{:dala, "~> 0.12.1"}`.
- [x] 3.2 Extend `test/onboarding/generator_test.exs` Stage 3 so a fresh Hex project asserts the resolved `dala` version excludes stale preview modules and `mix dala.install` compiles without the `Phoenix.LiveView` error; verify the onboarding generator tests pass against published `0.12.1`.
- [x] 3.3 Prepare and publish the updated `dala_new` archive version so `mix archive.install hex dala_new` installs the fixed pin; verify `mix dala.new` in Hex mode emits the `0.12.1` dependency.

## 4. End-to-end integration verification

- [x] 4.1 From a clean workspace with the published archives/packages, run `mix dala.new`, `mix deps.get`, and `mix dala.install`; verify all commands exit 0 and output has no `module Phoenix.LiveView is not loaded` error.
- [x] 4.2 Verify a clean consumer project with only `dala` runtime dependencies compiles `dala 0.12.1` under `MIX_ENV=prod mix compile`; confirm `deps/dala/lib/dala_preview` is absent.

## Workflow follow-up

- Archive this change after implementation and release verification are complete.
- Confirm the `release-packaging` capability is present in `openspec/specs/release-packaging/spec.md`.

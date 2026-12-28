# Release Packaging Specification

## Purpose

Ensures Dala's published Hex release contains only production-compilable runtime modules and that fresh consumer projects can install and compile it without dev or test dependencies present.

## Requirements

### Requirement: Release package excludes dev-only tooling
The published `dala` package SHALL exclude development-only tooling and stale dev prototype modules from its packaged source files. Dev UI designer and preview code SHALL remain outside the packaged runtime sources.

#### Scenario: Packaging excludes dev-only modules
- **WHEN** the `dala` Hex package is built
- **THEN** the package file list contains no `dev_tools/**` entries and no stale `lib/dala_preview/**` modules
- **AND** the supported designer tooling remains available under `dev_tools/` in the repository

### Requirement: Packaged runtime sources compile without dev dependencies
All modules shipped under `lib/` SHALL compile using only `dala`'s runtime dependencies; they MUST NOT require dependencies declared only for `:dev` or `:test` environments.

#### Scenario: Dependency compilation without Phoenix LiveView
- **WHEN** a consumer project compiles `dala` as a dependency and `phoenix_live_view` is not installed
- **THEN** compilation of the `dala` dependency succeeds without an unloaded-module error for `Phoenix.LiveView`

### Requirement: Fresh project install succeeds against the fixed release
A project generated from the published `dala_new` generator in Hex mode SHALL resolve a fixed `dala` release and complete `mix dala.install` without a dependency compilation error.

#### Scenario: Install a freshly generated Hex project
- **WHEN** a developer generates a project with `mix dala.new` and runs `mix deps.get` followed by `mix dala.install`
- **THEN** the generated project depends on a fixed `dala` release that excludes the stale preview modules
- **AND** `mix dala.install` completes successfully with `dala` compiled

### Requirement: Packaging regression check
The project SHALL provide an automated check that fails when packaged runtime sources reference dev/test-only dependencies or when known dev-only modules appear under the packaged `lib/` tree.

#### Scenario: Regression check detects leaked dev module
- **WHEN** a file under `lib/` requires `Phoenix.LiveView` or a stale `lib/dala_preview/` file is present while running the packaging check
- **THEN** the check fails and identifies the offending file

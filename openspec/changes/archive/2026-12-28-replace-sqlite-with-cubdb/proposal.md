# Proposal

## Why

Dala's default app persistence is Ecto + `ecto_sqlite3`, which drags the native `exqlite` SQLite NIF into every iOS/Android build. That forces per-platform NIF cross-compilation, static NIF linking on iOS devices, deploy-time exqlite library/symlink setup on Android, and Ecto-driven crypto/EEx shims in generated build scripts. CubDB is a pure-Elixir embedded key-value database (ACID transactions, MVCC reads, crash-safe append-only storage, no native dependencies), so replacing SQLite with CubDB removes the most fragile native build/deploy path while keeping durable on-device persistence.

## What Changes

- Replace Ecto + SQLite in native and LiveView generated projects with `cubdb` (`~> 2.0`): generate a named CubDB store started from `DALA_DATA_DIR` (with a local dev fallback), use plain structs/contexts instead of Ecto repos, schemas, and migrations.
- Replace `examples/verify_app`'s Ecto Repo, `Round` schema, and migrations with a CubDB-backed round store; history persists newest-first across app restarts.
- Remove SQLite/exqlite-specific build, deploy, and release machinery: the `sqlite3_nif` CMake library target, iOS exqlite cross-compile/static archive steps, Android exqlite deploy/symlink setup, exqlite bundling in release tarballs, and the Rust `dala_static_sqlite_nif` / `static_sqlite_nif` static NIF table feature flags.
- Update active docs to describe CubDB usage (keys/ranges, transactions, data directory, backup/compaction) and remove Ecto/SQLite setup instructions. `Dala.Platform.State` remains on `:dets` and is out of scope.
- **BREAKING**: newly generated projects no longer include Ecto, `ecto_sqlite3`, or `exqlite`; Mix Ecto tasks and migrations no longer apply; existing on-device SQLite `app.db` data is not automatically migrated (new CubDB data lives in its own directory).

## Capabilities

### New Capabilities

- `data-persistence`: default local persistence for generated Dala apps and the verification app uses CubDB, stores data under the platform app data directory, survives app restarts, supports ordered collections and editable notes, and requires no native SQLite NIF or Ecto migrations.

### Modified Capabilities

<!-- None. -->

## Impact

- This repo: `examples/verify_app` (deps, app start, DB/rounds/list screen, config, migrations, `ios/build.sh`, Android `CMakeLists.txt`), `ios/rust/**` and `native/dala_beam/**` (remove static SQLite NIF table branch/features), `guides/data.md`, `guides/getting_started.md`, `guides/README.md`, `guides/ios_physical_device.md`, active references in `docs/reference/issues.md`, `lib/dala/platform/state.ex` docs.
- Cross-repo (coordinated): `dala_new` templates, generators, and tests (native Rock-Paper-Scissors starter and LiveView Notes starter); `dala_dev` build/deploy/release scripts, tests, and docs (remove exqlite setup/bundling and SQLite NIF linking).
- Dependencies: add `{:cubdb, "~> 2.0"}` to `examples/verify_app` and generated projects; remove `ecto_sqlite3` and its transitive Ecto/exqlite dependencies from those apps. No new dependency in `dala` core.
- Targets: iOS simulator/device and Android emulator/device; persistence verified across app restarts with no SQLite NIF artifacts present.

# Design

## Context

See `proposal.md` — Why. Today `examples/verify_app` and the `dala_new` native/LiveView templates depend on `ecto_sqlite3`, which pulls `exqlite` and its native `sqlite3_nif`. That NIF drives a chain of platform-specific workarounds:

- iOS simulator templates cross-compile `sqlite3_nif.so`; iOS device builds compile a static `sqlite3_nif.a`, register `sqlite3_nif_nif_init` in Rust `driver_tab_ios.rs` behind `static_sqlite_nif` / `dala_static_sqlite_nif`, pass `-DDALA_STATIC_SQLITE_NIF`, and link the archive (`dala_dev` build/release scripts).
- Android compiles `sqlite3_nif` in `CMakeLists.txt`, ships it in `jniLibs`, and `dala_dev` pushes `exqlite` BEAMs into an OTP lib directory and creates a `sqlite3_nif.so` symlink at deploy time.
- Build scripts copy Ecto/exqlite/dependency BEAMs and migration `.exs` files, and Ecto also motivated the crypto shim and EEx copies.
- Release tarball scripts require `EXQLITE_BUILD` and bundle `exqlite` BEAMs.

CubDB 2.0.2 is a pure-Elixir embedded key-value database with no runtime dependencies (only `logger`), ACID transactions, MVCC concurrent reads, crash-safe append-only B-tree storage, automatic compaction, and per-write file sync (`auto_file_sync` defaults to `true`). It ships only BEAM files, so no native toolchain, symlink, or static NIF table entry is needed. Native launchers already export `DALA_DATA_DIR` pointing at the platform app-private persistent directory.

`Dala.Platform.State` is a separate `:dets`-backed preference store and is not changed; only its documentation references to a SQLite database are corrected.

## Goals / Non-Goals

**Goals:**

- Make CubDB the default local persistence layer for newly generated native and LiveView Dala apps and for `examples/verify_app`.
- Keep starter persistence behavior: Rock Paper Scissors round history newest-first (native) and Notes CRUD with welcome seeds (LiveView).
- Resolve the store directory from `DALA_DATA_DIR` with a deterministic writable host fallback and durable writes across restarts.
- Remove every active SQLite/exqlite build, deploy, release, and static NIF code path from this repo and coordinated `dala_dev`/`dala_new` changes.
- Rewrite active persistence documentation around CubDB and state the lack of automatic SQLite data migration.

**Non-Goals:**

- No SQL query layer, Ecto adapter, migrations framework, or schema DSL for CubDB.
- No migration of existing on-device SQLite `app.db` data (documented as requiring a custom one-time migration if needed).
- No change to `Dala.Platform.State` (`:dets`), `Dala.Storage` file/blob APIs, or the crypto/EEx shims used by other parts of the stack.
- No CubDB dependency added to the core `dala` library; it is an app/template dependency only.
- No attempt to remove historical archived plans/issues that describe past SQLite work beyond annotating them as superseded.

## Decisions

### 1. Use CubDB directly, without Ecto

- **Decision:** Depend on `{:cubdb, "~> 2.0"}` in generated apps and `examples/verify_app`; remove `ecto_sqlite3` and its transitive dependencies. Provide small app-level store/context modules around `CubDB` instead of an Ecto Repo.
- **Why:** There is no maintained Ecto adapter for CubDB; Ecto's SQL/migration model does not fit a schema-less ordered KV store, and pulling Ecto would retain unnecessary dependencies and EEx/crypto requirements.
- **Alternatives considered:** Custom Ecto adapter (large scope, fights Ecto's relational assumptions); `:dets` directly (already used by `Dala.State`, but lacks ordered range selection, transactions, compaction, and the same crash-robustness story); JSON files (no transactions/concurrency/crash safety).

### 2. Store module and data layout

Each app gets a named, supervised/started CubDB process and plain structs/contexts:

- `MyApp.DB` (and `VerifyApp.DB`) owns lifecycle:
  - `default_data_dir/0` = `Path.join(base, "cubdb")` where `base = System.get_env("DALA_DATA_DIR") || Path.join(File.cwd!(), "priv/data")`.
  - `start_link/1` creates the directory, then calls `CubDB.start_link(data_dir: dir, name: Keyword.get(opts, :name, __MODULE__), auto_file_sync: true, auto_compact: true)` (defaults explicit for clarity). Starting from an existing directory reopens its data; starting twice on the same directory is avoided by using one registered process.
- **Keys:** composite keys per collection using Erlang term ordering, e.g. `{:rounds, id}` and `{:notes, id}`. IDs are positive integers allocated atomically with the insert inside `CubDB.transaction/2` by incrementing a counter key (`:next_round_id`, `:next_note_id`) — this avoids timestamp collisions and keeps stable IDs for edit/delete.
- **Ordering/reading:** `Rounds.list/0` uses `CubDB.select(DB, min_key: {:rounds, 0}, max_key: {:rounds, nil}, reverse: true)` so newest IDs return first. `Notes.list/0` selects the `{:notes, _}` range and sorts by `updated_at` descending in Elixir (starter-scale data); range bounds follow the CubDB HOWTO pattern (`nil` sorts above numbers).
- **Data shapes:**
  - `VerifyApp.Round` / `MyApp.Round`: plain `defstruct` with `user_choice`, `computer_choice`, `result`, `inserted_at` (`NaiveDateTime`, truncated to seconds so existing renderer/`format_time` works unchanged).
  - LiveView `MyApp.Note`: plain `defstruct` with `id`, `title`, `body`, `inserted_at`, `updated_at`; `MyApp.Notes` provides `list/0`, `get/1`, `create/0`, `update/2`, `delete/1`, validation/trimming, and seed-when-empty behavior.
- **Startup wiring:**
  - Native template + `verify_app`: in `on_start/0`, replace `ensure_all_started(:ecto_sqlite3)` / Repo / `Ecto.Migrator` with `{:ok, _} = MyApp.DB.start_link()` before `Dala.Screen.start_root/1`.
  - LiveView template: remove Ecto startup/migrator from `DalaApp`; add `MyApp.DB` as a child in `MyApp.Application` before `Endpoint` so both `mix phx.server` and on-device boot start it.
- **Host fallback:** Use `File.cwd!()/priv/data` (not `HOME`) so local runs stay project-local and multiple projects don't collide; add `priv/data/` to generated `.gitignore` (and `examples/verify_app/.gitignore`). Keep `DALA_DATA_DIR` first so device storage stays in `getFilesDir()`/`NSDocumentDirectory`.
- **Durability:** Keep CubDB `auto_file_sync: true` so writes survive immediate termination (consistent with `Dala.State.put/2` docs); verify on iOS and Android devices/simulators. Use `DALA_DATA_DIR/cubdb/` so data never touches an existing `app.db`.

### 3. Add tests at the right seams

- `examples/verify_app`: add an ExUnit test that starts `VerifyApp.DB` in a unique temp directory, inserts rounds through `VerifyApp.Rounds`, asserts newest-first ordering, closes/restarts the DB process, and asserts persistence. Run `mix compile` and `mix test` in `examples/verify_app`.
- `dala_new`: update `project_generator_test.exs`, `live_view_generator_test.exs`, and `live_view_patcher_test.exs` to assert generated projects declare `cubdb`, define CubDB store/context modules, omit `ecto_sqlite3`/`Ecto.*`/migrations/`ecto_repos`, and build scripts/CMake omit exqlite/sqlite NIF steps. Verify generated native and LiveView fixture outputs compile where the existing suite supports it.
- `dala_dev`: update tests for build/release script generators and deployer helpers to assert no `exqlite`/`sqlite3_nif`/`DALA_STATIC_SQLITE_NIF` require or link steps and no tarball `EXQLITE_BUILD` requirement; existing deploy tests must stay green.
- Device verification: deploy rebuilt `examples/verify_app` to iOS simulator and Android emulator, play rounds, restart app, confirm `Dala.Test.assigns`/tree shows persisted rounds and no `libsqlite3_nif.so`/static SQLite symbols/feature flags in build output; exercise LiveView Notes persistence on at least one target if generated project is deployed.

### 4. Remove SQLite NIF from native/build/deploy/release paths

- **Templates/examples:** Remove `sqlite3_nif` target from `CMakeLists.txt` (template + verify_app), remove exqlite OTP-lib install/cross-compile/`sqlite3_nif.a` sections from template/verify_app `ios/build.sh`; copy `_build/dev/lib/cubdb/ebin/*` (and other actual runtime deps) to flat BEAMS_DIR; remove Ecto dep copies (`ecto`, `ecto_sql`, `ecto_sqlite3`, `exqlite`, `db_connection`, `decimal`, `telemetry`, `nimble_parsec`) and migration copying. Leave crypto shim/EEx copies as-is (shared stack/LiveView needs; not SQLite-specific work).
- **Rust driver tables:** In `ios/rust/src/driver_tab_ios.rs` and `native/dala_beam/src/driver_tab_ios.rs`, delete the `#[cfg(feature = "...sqlite...")]` 12-entry table branch and `sqlite3_nif_nif_init` extern/init entry; keep a single 11-entry table. Remove `static_sqlite_nif` from `ios/rust/Cargo.toml` and `dala_static_sqlite_nif` from `native/dala_beam/Cargo.toml`; update `native/dala_beam/README.md` and `CONVERSION_SUMMARY.md`. `dala_dev` build/release scripts stop compiling/linking `sqlite3_nif.a` and drop `-DDALA_STATIC_SQLITE_NIF`.
- **dala_dev deploy/release:** Delete `setup_exqlite_android/0` and its helpers (`push_exqlite_runas`, `create_exqlite_nif_symlink`, `exqlite_version`) and the call from `Deploy.Android.deploy/3`; keep generic `setup_app_priv_android` (reword comment away from migrations) and keep `Deploy.Beams` runtime dependency collection generic (it already copies all runtime deps, so `cubdb` BEAMs are deployed without special-casing). Release tarball scripts (`tarball_android_arm64.sh`, `tarball_android_arm32.sh`, README) no longer accept/require `EXQLITE_BUILD`, stage `exqlite`, or verify it.

### 5. LiveView generator patch changes (`dala_new`)

- Replace `inject_ecto_sqlite3_dep` with `inject_cubdb_dep` (pattern fails loudly with a clear warning if `phx.new` output changes).
- Remove `patch_config_for_ecto` and dev Repo config injection (no database config needed); keep port config patches.
- Replace `repo_content`, `note_content`, `notes_content`, `migration_content` with `db_content`, `note_content` (plain struct), `notes_content` (CubDB context with seeds/CRUD), and omit migration generation/`priv/repo/migrations`; patch `application.ex` to insert `{Module.DB, []}` before Endpoint; update `DalaApp` to remove `ensure_all_started(:ecto_sqlite3)` and `Ecto.Migrator` + `migrations_dir/0`.
- Update LiveView-specific `ios/build.sh` generation to copy `cubdb` instead of Ecto/exqlite, remove exqlite install/static NIF/migrations sections; update generated Notes copy that says "changes persist to SQLite" → CubDB.
- `LiveViewGenerator.liveview_phoenix_owned?/3` keeps skipping native template `lib/app_name/` and `priv/` subtrees (still appropriate; no migration files are generated).

### 6. Documentation and cleanup

- Rewrite `guides/data.md` as the CubDB guide: overview table (CubDB, key-value/ordered collections, `DALA_DATA_DIR` path, no migrations), dependency/setup snippet, generated `DB`/context pattern, `put`/`get`/`delete`/`select` examples, composite-key newest-first pattern, transactions/atomic IDs, notes CRUD example, durability/compaction/backup (`CubDB.back_up/2`), concurrency notes, when to use CubDB vs `Dala.Platform.State` (`:dets` small prefs) vs `Dala.Storage` (files/blobs), and explicit "existing SQLite data is not migrated; use a one-time custom migration" warning.
- Update `guides/getting_started.md` (remove Ecto create/migrate step for generated LiveView; update persistence link text), `guides/README.md` row, `guides/ios_physical_device.md` (remove exqlite static NIF instructions/troubleshooting), `lib/dala/platform/state.ex` moduledoc (`When to use this vs Ecto` → CubDB/app persistence; remove SQLite DB path reference), and annotate `docs/reference/issues.md` + `docs/plans/app_store_plan.md` historical SQLite/exqlite entries as resolved/superseded.
- Update `dala_new/lib/mix/tasks/dala.new.ex` post-generation instructions that mention `mix ecto.create && mix ecto.migrate`.

## Risks / Trade-offs

- **[CubDB `:file.sync` behavior on iOS/Android sandbox]** → Keep `auto_file_sync: true` and verify write → app kill → relaunch on both targets during apply; if a platform cannot sync, surface startup/write errors rather than silently disabling durability, and document the limitation.
- **[Existing apps/data on SQLite]** → New CubDB directory is separate; never touch `app.db`; document custom migration; verify_app demo history intentionally starts fresh.
- **[Removing Rust static SQLite NIF feature flags is breaking for out-of-tree users]** → Call out as breaking in proposal/docs/changelog; ensure no in-repo build script passes the removed features/defines; users needing SQLite can keep using older dala or add their own NIF linkage, not supported by default templates.
- **[CubDB serializes writes and has no SQL queries/indexes]** → Acceptable for starter/demo workloads; reads are concurrent snapshots; docs explain context-module filtering/sorting and point to alternative storage if relational querying is required.
- **[LiveView generator patterns drift with `phx.new`]** → Existing warning + tests cover injection patterns (`inject_cubdb_dep`, `application.ex` child insertion); fail loudly with actionable messages when patterns no longer match.
- **[Cross-repo drift between `dala`, `dala_new`, and `dala_dev`]** → Land coordinated tasks; tests in all three repos assert no SQLite/exqlite references in generated projects/build tooling and CubDB wiring works end-to-end.

## Migration Plan

1. Update `examples/verify_app` to CubDB and add persistence tests; remove its SQLite NIF build/CMake/config/migration pieces.
2. Update `dala_new` native and LiveView templates/generators/tests; regenerate/mirror `verify_app` parity where applicable.
3. Update `dala_dev` build/deploy/release scripts/guards/tests/docs; remove exqlite/sqlite NIF setup.
4. Remove SQLite static NIF table branches/features in `ios/rust` and `native/dala_beam`; update native docs.
5. Rewrite/update active documentation and annotate historical notes.
6. Run Elixir tests in `dala`, `dala_new`, `dala_dev`; compile verify_app; run format/credo checks; rebuild and deploy `verify_app` to iOS simulator and Android emulator to confirm restart persistence and absence of sqlite NIF artifacts.

Rollback: revert the coordinated commits; CubDB data lives in a separate `cubdb/` directory and does not overwrite `app.db`, so reverting restores the previous SQLite path with its existing data intact.

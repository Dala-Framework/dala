# Tasks

## 1. Verification app (`examples/verify_app`)

- [x] 1.1 Replace `ecto_sqlite3` with `{:cubdb, "~> 2.0"}` in `examples/verify_app/mix.exs`, refresh `mix.lock`, remove the Ecto config in `config/config.exs`, add `priv/data/` to `.gitignore`; verify `mix deps.get && mix compile` succeeds and `mix.lock` contains no `ecto*`/`exqlite` entries.
- [x] 1.2 Add `VerifyApp.DB` (CubDB process starting in `Path.join(base, "cubdb")` with `base = DALA_DATA_DIR` or `Path.join(File.cwd!(), "priv/data")`, `auto_file_sync: true`, `auto_compact: true`) and `VerifyApp.Rounds` (atomic `:next_round_id` counter in a CubDB transaction, keys `{:rounds, id}`, newest-first reverse `select`), convert `VerifyApp.Round` to a plain struct with `NaiveDateTime` `inserted_at`, start the DB in `VerifyApp.App.on_start/0`, and delete `repo.ex` plus `priv/repo/migrations`; verify `mix compile` succeeds and no `Ecto.*` modules remain in app source.
- [x] 1.3 Update `VerifyApp.ListScreen` to use `VerifyApp.Rounds` instead of `Ecto.Query`/Repo calls while preserving the existing renderer/time formatting; verify screen code compiles and a manual round insert/list returns newest first.
- [x] 1.4 Add `examples/verify_app/test/verify_app/rounds_test.exs` covering insert + newest-first ordering + persistence after closing/restarting `VerifyApp.DB` in a unique temp `data_dir`; verify `mix test` passes.
- [x] 1.5 Remove SQLite/exqlite sections from `examples/verify_app/ios/build.sh` and `examples/verify_app/android/app/src/main/jni/CMakeLists.txt` (drop exqlite/ecto BEAM copies, exqlite OTP lib install, sqlite3_nif cross-compile/CMake target, migration copy), copy `_build/dev/lib/cubdb/ebin/*` into the flat BEAMS_DIR instead; verify `bash -n examples/verify_app/ios/build.sh` passes and `rg -i "sqlite|exqlite|ecto" examples/verify_app/{ios,android,config,lib,mix.exs}` reports no matches.

## 2. Generator templates and patches (`dala_new`)

- [x] 2.1 Update native templates (`mix.exs.eex`, `config/config.exs.eex`, `app.ex.eex`, `list_screen.ex.eex`, `.gitignore.eex`) and replace `repo.ex.eex`/Ecto `round.ex.eex`/migrations with CubDB `db.ex.eex`, plain-struct `round.ex.eex`, and a `rounds.ex.eex` context; verify template files compile as part of generated project output and contain `cubdb` with no `ecto_sqlite3`/`Ecto.`/`mix ecto` references.
- [x] 2.2 Update native build templates (`ios/build.sh.eex`, `android/app/src/main/jni/CMakeLists.txt.eex`) to bundle `cubdb` and omit exqlite/sqlite3_nif install, cross-compile, static archive, CMake target, and migrations; verify generator tests assert the bundled `cubdb` copy and absence of `sqlite3_nif`/`exqlite`.
- [x] 2.3 Update `LiveViewGenerator` and `LiveViewPatcher`: inject `{:cubdb, "~> 2.0"}` instead of `ecto_sqlite3`, remove `patch_config_for_ecto`/dev Repo config, generate CubDB `DB`/plain-struct `Note`/CubDB `Notes` context (seeds only when empty, CRUD, newest updated first), patch `application.ex` to start `{Module.DB, []}` before Endpoint, remove Ecto startup/migrator/migrations from `dala_app` content, update LiveView `ios/build.sh` content and `dala.new` post-generation instructions; verify generated LiveView fixture source compiles and has no Ecto/SQLite references.
- [x] 2.4 Update `dala_new` tests (`project_generator_test.exs`, `live_view_generator_test.exs`, `live_view_patcher_test.exs`) for CubDB wiring, no migrations/Ecto config, CubDB build copies, and updated Notes copy; verify `mix test`, `mix format --check-formatted`, and `mix credo --strict` pass in `dala_new` and update its CHANGELOG/README notes if SQLite is mentioned.
- [x] 2.5 Add/extend a LiveView starter persistence test or generator test covering Notes CRUD/seed-once behavior against a temp CubDB directory; verify the test passes in `dala_new`.

## 3. Build, deploy, and release tooling (`dala_dev`)

- [x] 3.1 Remove `setup_exqlite_android/0` and its helper functions/call from `DalaDev.Deploy.Android`; keep generic app priv sync (reword comment away from migrations) and verify deployer tests plus `mix test test/dala_dev/deployer_test.exs test/dala_dev/deployer_deploy_all_test.exs` pass.
- [x] 3.2 Remove exqlite static NIF build/link logic and `-DDALA_STATIC_SQLITE_NIF` from `DalaDev.Build.Ios.Script` and `DalaDev.Release.Script`; remove `EXQLITE_BUILD`/exqlite staging/verification from `scripts/release/tarball_android_arm64.sh`, `tarball_android_arm32.sh`, and release README; verify script-generator tests pass and `bash -n` succeeds on the tarball scripts.
- [x] 3.3 Update `dala_dev` docs/CHANGELOG/mix task hints that mention `exqlite` only as an active requirement, and verify `rg -i "exqlite|sqlite3_nif|DALA_STATIC_SQLITE_NIF" dala_dev/lib dala_dev/scripts dala_dev/guides` has no active matches; run `mix test`, `mix format --check-formatted`, and `mix credo --strict` in `dala_dev`.

## 4. Native Rust tables and documentation (`dala`)

- [x] 4.1 Remove the `static_sqlite_nif` / `dala_static_sqlite_nif` feature flags and 12-entry SQLite NIF table branches from `ios/rust/src/driver_tab_ios.rs`, `ios/rust/Cargo.toml`, `native/dala_beam/src/driver_tab_ios.rs`, and `native/dala_beam/Cargo.toml`; keep the single 11-entry table and update `native/dala_beam/README.md` and `CONVERSION_SUMMARY.md`; verify `rg "sqlite3_nif|static_sqlite_nif" ios native/dala_beam` has no matches and Rust sources parse/build where the existing native toolchain allows.
- [x] 4.2 Rewrite `guides/data.md` for CubDB (setup, `DALA_DATA_DIR`/fallback path, `put/get/delete/select`, composite keys and reverse ordering, transactions/atomic IDs, notes CRUD example, backup `CubDB.back_up/2`, compaction/file sync, choosing CubDB vs `Dala.Platform.State` vs `Dala.Storage`, no automatic SQLite `app.db` migration) and update `guides/getting_started.md`, `guides/README.md`, `guides/ios_physical_device.md`, `lib/dala/platform/state.ex` docs, and `CHANGELOG.md`; verify docs contain no active Ecto/SQLite setup instructions and `mix format --check-formatted` passes for edited Elixir files.
- [x] 4.3 Annotate historical SQLite/exqlite entries in `docs/reference/issues.md` and `docs/plans/app_store_plan.md` as resolved/superseded by this change (or remove stale actionable guidance); verify active grep over `guides/`, `lib/`, `examples/verify_app/`, `ios/rust/`, `native/dala_beam/` finds only intentional migration-note references.

## 5. Integration and device verification

- [x] 5.1 Run the full host check matrix for touched repos: `examples/verify_app` `mix test` and `mix compile`; `dala` relevant tests (including any docs/format checks) with `mix format --check-formatted` and `mix credo --strict`; `dala_new` and `dala_dev` `mix test`, `mix format --check-formatted`, `mix credo --strict`; record any failures and fix before proceeding.
- [x] 5.2 Rebuild and deploy `examples/verify_app` to the iOS simulator and Android emulator (`mix dala.deploy --native`), play Rock Paper Scissors rounds, restart the app, and verify via `Dala.Test` that persisted rounds reload newest-first; verify build outputs/device artifacts contain no `sqlite3_nif`/`exqlite` files and no SQLite NIF static table entry; record evidence in `docs/device_verification_runs/` and update the matrix if needed.
- [x] 5.3 Generate a fresh native project with `mix dala.new` (and inspect a LiveView generated fixture) and verify `mix deps.get && mix compile` resolves `cubdb` with no Ecto/SQLite dependency; run a final repository-wide grep for active `sqlite`/`exqlite`/`ecto_sqlite3` references and confirm only intentional historical/migration-note matches remain.

## Workflow follow-up

- Archive the change after review and complete device verification, then confirm the `data-persistence` spec is present in `openspec/specs/`.

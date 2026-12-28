# Data Persistence Specification

## Purpose

Dala applications and the verification app use CubDB as the default on-device persistence layer so local data survives restarts without Ecto migrations or native SQLite NIF build steps.

## Requirements

### Requirement: Default embedded persistence for generated projects
Generated native and LiveView Dala projects SHALL use CubDB (`~> 2.0`) as their default local persistence layer and SHALL NOT depend on Ecto, `ecto_sqlite3`, `exqlite`, or SQL migration tooling for starter app data.

#### Scenario: Native project generation
- **WHEN** a developer generates a native Dala project
- **THEN** the generated `mix.exs` declares `cubdb` and does not declare `ecto_sqlite3`
- **AND** generated source provides a CubDB-backed store and plain data structs with no `Ecto.Repo`, `Ecto.Schema`, or migration files

#### Scenario: LiveView project generation
- **WHEN** a developer generates a LiveView Dala project
- **THEN** dependency injection adds `cubdb` and does not add `ecto_sqlite3` or `ecto_repos` configuration
- **AND** the generated Notes starter stores, lists, updates, and deletes notes through CubDB with no migrations

### Requirement: Durable app-data directory persistence
Generated apps SHALL store CubDB data in a dedicated directory under the platform app data directory (`DALA_DATA_DIR` when set) or a deterministic writable project-local fallback off-device, creating parent directories as needed, and persisted entries MUST survive app process restarts.

#### Scenario: Device data directory
- **WHEN** a generated app or verification app starts on iOS or Android with `DALA_DATA_DIR` set
- **THEN** its CubDB directory is created beneath `DALA_DATA_DIR`
- **AND** data written before an app restart is readable after restart

#### Scenario: Host fallback without device environment
- **WHEN** the app runs on a host without `DALA_DATA_DIR`
- **THEN** the store resolves to a writable project-local directory and write/read round-trips succeed

### Requirement: Ordered round history in verification app
The verification app's Rock Paper Scissors screen SHALL persist each completed round (user choice, computer choice, result, timestamp) in CubDB, load persisted rounds newest-first on mount, and continue working with fresh storage and no database migrations.

#### Scenario: Round persists and orders newest-first
- **WHEN** completed rounds are stored in the verification app
- **THEN** reading history returns all rounds ordered by most recent first

#### Scenario: History survives restart
- **WHEN** the verification app is stopped and restarted after playing rounds
- **THEN** the same rounds are loaded from the CubDB store without re-seeding or migrating

### Requirement: Editable notes persistence in LiveView starter
The LiveView starter Notes feature SHALL list, seed-when-empty, create, update, and delete notes persisted in CubDB, ordering notes by most recently updated and preserving them across restarts.

#### Scenario: Notes CRUD round-trip
- **WHEN** a user creates, edits, and deletes notes in the generated LiveView starter
- **THEN** each change is reflected in the CubDB-backed list and remains after the app restarts

#### Scenario: Empty store seeds once
- **WHEN** the Notes feature starts against an empty CubDB store
- **THEN** the welcome seed notes are inserted
- **AND** a non-empty store is not re-seeded on later restarts

### Requirement: No native SQLite NIF in build and release paths
Dala's templates, verification app, native driver tables, and build/deploy/release tooling SHALL NOT compile, link, bundle, symlink, or require sqlite3/exqlite NIF artifacts; generated apps SHALL deploy using pure-Elixir dependencies only.

#### Scenario: Generated build configuration omits SQLite NIF
- **WHEN** a generated app's iOS build script or Android CMake configuration is inspected or run
- **THEN** it contains no sqlite3_nif/exqlite compile target, static archive, or exqlite installation step

#### Scenario: Native driver table and deploy/release tooling omit SQLite NIF
- **WHEN** the iOS Rust static NIF table is compiled and deploy/release scripts run
- **THEN** no SQLite NIF initializer or SQLite feature flag is present or required
- **AND** release runtime tarballs no longer require `EXQLITE_BUILD` or bundle exqlite BEAMs

### Requirement: CubDB documentation replaces SQLite guidance
Active documentation SHALL describe CubDB as the default persistence layer, including basic get/put/delete/select usage, composite keys and range ordering, the app data directory lifecycle, backup/compaction, and restart durability, and SHALL NOT instruct users to use Ecto or SQLite migrations for default app persistence. `Dala.Platform.State` documentation SHALL describe its own dets-backed storage without referencing a SQLite database.

#### Scenario: Persistence guide reflects CubDB
- **WHEN** a developer reads `guides/data.md` or getting-started links
- **THEN** the documentation presents CubDB usage and setup without Ecto/SQLite instructions
- **AND** `Dala.Platform.State` docs reference its dets storage and app data directory only

### Requirement: No automatic SQLite data migration
Replacing SQLite SHALL place CubDB data in its own directory and MUST NOT silently read, modify, or delete an existing SQLite `app.db`; documentation SHALL state that existing SQLite data requires a custom one-time migration if needed.

#### Scenario: Existing SQLite file is ignored
- **WHEN** an app previously using SQLite starts with the CubDB replacement and an existing `app.db` is present
- **THEN** the app starts with a fresh CubDB store in its own directory and leaves `app.db` untouched

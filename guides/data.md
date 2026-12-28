# Data & Persistence

Use this guide for local data/persistence patterns used by Dala apps (including CubDB-style local storage patterns where applicable).

Every generated Dala app ships with [CubDB](https://hexdocs.pm/cubdb), a pure-Elixir embedded key-value database, for local persistence. It needs no native NIF and no migrations, so it works the same on iOS, Android, and your development machine.

| | CubDB |
|---|---|
| Backed by | Pure Elixir (`cubdb ~> 2.0`) — no native code |
| Best for | Structured local data, ordered collections, notes, history |
| API | `get` / `put` / `delete` / `select` / transactions |
| Setup | None — started with your app |
| Storage | Dedicated `cubdb/` directory under `DALA_DATA_DIR` (or `priv/data/` in local dev) |

## How it works

Generated apps include a small `DB` module that starts CubDB and resolves its data directory:

```elixir
defmodule MyApp.DB do
  def start_link(opts \\ []) do
    data_dir = Keyword.get(opts, :data_dir, default_data_dir())
    File.mkdir_p!(data_dir)
    name = Keyword.get(opts, :name, __MODULE__)

    CubDB.start_link(
      data_dir: data_dir,
      name: name,
      auto_file_sync: true,
      auto_compact: true
    )
  end

  def default_data_dir do
    base =
      System.get_env("DALA_DATA_DIR") ||
        Path.join(File.cwd!(), "priv/data")

    Path.join(base, "cubdb")
  end
end
```

The native launchers set `DALA_DATA_DIR` to the platform's app-private persistent directory (`getFilesDir()` on Android, `NSDocumentDirectory` on iOS). Off-device, the store falls back to `priv/data/cubdb` in the project directory (ignored by git). Data survives app kills and restarts.

The store is started for you:

- **Native apps** — `MyApp.DB.start_link()` in `on_start/0`.
- **LiveView apps** — `{MyApp.DB, []}` in the `MyApp.Application` supervision tree.

## Basic operations

Keys and values can be any Elixir term. `CubDB.put/3`, `get/2`, and `delete/2` return directly:

```elixir
:ok = CubDB.put(MyApp.DB, :theme, :citrus)
:citrus = CubDB.get(MyApp.DB, :theme)
:nil = CubDB.get(MyApp.DB, :missing)      # default is nil; pass a default as 3rd arg
:ok = CubDB.delete(MyApp.DB, :theme)
```

## Collections and ordering

Use composite keys to keep collections in one database. CubDB stores keys sorted by Erlang term order, so ranges and reverse ordering are cheap:

```elixir
:ok = CubDB.put(MyApp.DB, {:people, 1}, %{name: "Margaret Hamilton"})
:ok = CubDB.put(MyApp.DB, {:people, 2}, %{name: "Alan Turing"})

# All people, ordered by key:
people =
  MyApp.DB
  |> CubDB.select(min_key: {:people, 0}, max_key: {:people, nil})
  |> Enum.map(fn {_key, value} -> value end)
```

`CubDB.select/2` returns a lazy stream and supports `reverse: true`. Newest-first history (as used by the Rock Paper Scissors starter) stores `{:rounds, id}` keys and reads them back in reverse:

```elixir
rounds =
  MyApp.DB
  |> CubDB.select(min_key: {:rounds, 0}, max_key: {:rounds, nil}, reverse: true)
  |> Enum.map(fn {_key, round} -> round end)
```

The generated `Rounds` module (`lib/my_app/rounds.ex`) wraps this pattern; `Round` is a plain struct, not an Ecto schema.

### Atomic IDs and transactions

To allocate stable IDs and write a record atomically, use a CubDB transaction with a counter key:

```elixir
id =
  CubDB.transaction(MyApp.DB, fn tx ->
    id = (CubDB.Tx.get(tx, :next_note_id) || 0) + 1

    tx =
      tx
      |> CubDB.Tx.put(:next_note_id, id)
      |> CubDB.Tx.put({:notes, id}, %{id: id, title: "Hello", body: "..."})

    {:commit, tx, id}
  end)
```

Transactions isolate writes; reads use MVCC snapshots and do not block or get blocked by writes.

## Notes example (LiveView starter)

The generated LiveView app includes `lib/my_app/db.ex`, a plain `MyApp.Note` struct, and a `MyApp.Notes` context with `list/0`, `get/1`, `create/0`, `update/2`, and `delete/1`. On first launch the context seeds three welcome notes only when the store is empty and records a seed marker, so deleting all notes does not re-seed them.

Add your own context functions beside it using the same key convention:

```elixir
defmodule MyApp.Notes do
  alias MyApp.{DB, Note}

  def list do
    DB
    |> CubDB.select(min_key: {:notes, 0}, max_key: {:notes, nil})
    |> Enum.map(fn {_key, note} -> note end)
    |> Enum.sort_by(&DateTime.to_unix(&1.updated_at, :microsecond), :desc)
  end

  def get(id) when is_integer(id), do: CubDB.get(DB, {:notes, id})
end
```

## Durability, compaction, and backups

- **File sync** — `auto_file_sync: true` (default) flushes each write to disk so data survives an immediate app kill. This matches `Dala.Platform.State.put/2`'s durability expectations.
- **Compaction** — `auto_compact: true` (default) reclaims disk space from CubDB's append-only B-tree automatically.
- **Backups** — create a consistent snapshot of the current state and open it as a normal CubDB database:

```elixir
:ok = CubDB.back_up(MyApp.DB, Path.join(MyApp.DB.default_data_dir(), "../backup"))
{:ok, copy} = CubDB.start_link(data_dir: backup_path)
```

- **Single writer per directory** — start only one CubDB process per data directory. The generated `MyApp.DB` registers a single named process; don't start a second one on the same directory.

## Choosing the right storage

| Need | Use |
|---|---|
| Small app preferences (theme, flags, last tab) | `Dala.Platform.State` (`:dets`-backed, started automatically) |
| Structured app data, ordered collections, notes/history | CubDB (`MyApp.DB`) |
| Files and binary blobs | `Dala.Storage` (`guides/storage.md`) |

CubDB is a key-value store, not a relational database: there is no SQL, no query planner, and no schema/migration layer. Filter, sort, and index in your context modules; for large relational workloads, add a dedicated data layer if needed.

## Existing SQLite data

Dala previously generated Ecto + SQLite (`ecto_sqlite3`/`exqlite`) persistence. Generated projects no longer include Ecto, SQLite dependencies, migrations, or SQLite NIF build steps. New apps store data under `<DALA_DATA_DIR>/cubdb/` and **do not read or modify an existing `app.db`**; the old file is left untouched. If you need the old rows, write a one-time custom migration that reads the SQLite file (for example with a temporary Ecto/exqlite dependency) and copies records into CubDB. There is no automatic conversion.

## Related guides

- [storage.md](storage.md)
- [screen_lifecycle.md](screen_lifecycle.md)
- [testing.md](testing.md)

# File Storage

Use this guide for app-local file/blob/photo storage APIs (`Dala.Storage.*`, `Dala.Media.Photos`) and platform caveats.

Dala provides a file storage API for reading, writing, and managing files on-device. `Dala.Storage` is the public facade (backed by `Dala.Storage.Storage`), and operations use named locations or safe location-relative paths instead of raw absolute paths.

## Locations

| Location | Persistence | User-visible | Backup |
|----------|-------------|--------------|--------|
| `:temp` | Ephemeral; may be purged by OS | No | No |
| `:documents` | Persists across sessions | iOS: yes (with `UIFileSharingEnabled`) | Yes |
| `:cache` | Persists until OS needs space | No | No |
| `:app_support` | Persists, hidden from user | No | Yes |

Resolve a location to its absolute path:

```elixir
{:ok, path} = Dala.Storage.resolve_dir(:documents)
path = Dala.Storage.dir(:documents)
#=> "/data/data/com.example.app/Documents"   (Android)
#=> "/var/mobile/Containers/Data/Application/.../Documents"  (iOS)
```

`resolve_dir/1` returns `{:error, :unknown_location}` for unsupported location atoms. `dir/1` raises `ArgumentError` for unknown locations and `RuntimeError` when a device location cannot be resolved.

On a non-device host (tests, local development, or when the NIF is unavailable), core locations resolve under `Application.get_env(:dala, :storage_root)`, `DALA_STORAGE_DIR`, or `System.tmp_dir!()/dala_storage`. On a real device, unavailable native storage returns a structured error instead of falling back to a host path.

## Path inputs

All path-taking storage operations accept either an absolute path or a `{location, relative_path}` tuple:

```elixir
{:ok, path} = Dala.Storage.write({:documents, "notes/day-1.txt"}, "hello")
{:ok, "hello"} = Dala.Storage.read({:documents, "notes/day-1.txt"})
```

Location-relative paths are resolved under the location root and may not escape it. Absolute relative segments, `..` traversal, and NUL bytes are rejected with `{:error, :invalid_path}`:

```elixir
{:error, :invalid_path} = Dala.Storage.resolve_path(:documents, "../outside.txt")
{:error, :invalid_path} = Dala.Storage.resolve_path(:documents, "/etc/passwd")
```

Whole-location operations (`list/1`, and destinations for `copy/2` and `move/2`) also accept a location atom.

## Basic Operations

### Create files

```elixir
# Create empty file (creates parent directories)
{:ok, path} = Dala.Storage.create({:temp, "new_file.txt"})

# Create file with content
{:ok, path} = Dala.Storage.create({:temp, "hello.txt"}, "Hello, World!")
```

### Read and write

```elixir
# Read file contents
{:ok, content} = Dala.Storage.read({:temp, "hello.txt"})
{:ok, text} = Dala.Storage.read_text({:temp, "hello.txt"})

# Write file contents (creates parent directories)
{:ok, path} = Dala.Storage.write({:temp, "data.bin"}, <<1, 2, 3>>)
{:ok, path} = Dala.Storage.write_text({:temp, "hello.txt"}, "Hello!")

# Append to file (creates parent directories and file if missing)
{:ok, path} = Dala.Storage.append({:temp, "log.txt"}, "New entry\n")
```

Absolute paths continue to work as well:

```elixir
{:ok, path} = Dala.Storage.write("/tmp/data.bin", <<1, 2, 3>>)
```

### Update existing files

```elixir
# Update returns {:error, :enoent} if file doesn't exist
{:ok, path} = Dala.Storage.update({:documents, "existing.txt"}, "New content")
{:error, :enoent} = Dala.Storage.update({:documents, "missing.txt"}, "Content")
```

### Delete files

```elixir
# Delete file
:ok = Dala.Storage.delete({:documents, "old.txt"})

# Delete non-empty directory
:ok = Dala.Storage.delete({:documents, "old_dir"}, force: true)
```

### Move and copy

```elixir
# Move to absolute path (creates parent directories)
{:ok, dest} = Dala.Storage.move({:documents, "old.txt"}, "/tmp/new.txt")

# Move to location (keeps original filename)
{:ok, dest} = Dala.Storage.move({:documents, "file.txt"}, :documents)

# Copy to a location-relative path
{:ok, dest} = Dala.Storage.copy({:documents, "file.txt"}, {:cache, "copies/file.txt"})

# Export to destination (creates parent dirs)
{:ok, dest} = Dala.Storage.export({:documents, "file.txt"}, "/tmp/backup/file.txt")
```

## File Information

```elixir
# Get file info
{:ok, info} = Dala.Storage.info({:temp, "clip.mp4"})
#=> %{
#   name: "clip.mp4",
#   path: "/tmp/clip.mp4",
#   size: 204800,
#   modified_at: ~U[2026-04-24 10:00:00Z],
#   type: :regular,
#   extension: ".mp4"
# }

# Quick checks
true = Dala.Storage.exists?({:temp, "file.txt"})
{:ok, 1024} = Dala.Storage.size({:temp, "file.txt"})
".mp4" = Dala.Storage.extension("clip.mp4")
```

## Listing and querying

```elixir
# List files in a location
{:ok, files} = Dala.Storage.list(:documents)
#=> ["/data/data/com.example.app/Documents/notes.txt", ...]

# List files in a location-relative directory
{:ok, files} = Dala.Storage.list({:documents, "notes"})

# List files in an absolute directory
{:ok, files} = Dala.Storage.list("/tmp")

# Get file metadata (legacy API)
{:ok, stat} = Dala.Storage.stat({:temp, "file.txt"})
#=> %{name: "file.txt", path: "/tmp/file.txt", size: 1024, modified_at: ~U[...]}
```

## Directory management

```elixir
# Ensure parent directories exist
:ok = Dala.Storage.ensure_dir({:documents, "new_dir/file.txt"})
```

## Platform-specific storage

### iOS (Dala.Storage.Apple)

Additional location:

```elixir
# iCloud Drive (nil if unavailable)
path = Dala.Storage.Apple.dir(:icloud)
```

Save to photo library:

```elixir
# In your screen
def handle_event(:save_photo, _params, socket) do
  socket = Dala.Storage.Apple.save_to_photo_library(socket, "/tmp/photo.jpg")
  {:noreply, socket}
end

# Handle async result
def handle_info({:storage, :saved_to_library, path}, socket) do
  {:noreply, socket}
end

def handle_info({:storage, :error, :save_to_library, reason}, socket) do
  {:noreply, socket}
end
```

### Android (Dala.Storage.Android)

External storage directory:

```elixir
# Scoped external storage (no permission required)
path = Dala.Storage.Android.external_files_dir(:documents)
#=> "/storage/emulated/0/Android/data/com.example.app/files/Documents"
```

Save to MediaStore (appears in Gallery/Files app):

```elixir
# In your screen
def handle_event(:save_to_gallery, _params, socket) do
  socket = Dala.Storage.Android.save_to_media_store(socket, "/tmp/image.jpg", :image)
  {:noreply, socket}
end

# Handle async result
def handle_info({:storage, :saved_to_library, path}, socket) do
  {:noreply, socket}
end

def handle_info({:storage, :error, :save_to_library, reason}, socket) do
  {:noreply, socket}
end
```

If a platform storage backend is unavailable or fails immediately, the calling screen receives the documented error message instead of crashing.

## File picker

Open the system file picker for user-selected files:

```elixir
# In your screen
def handle_event(:pick_file, _params, socket) do
  socket = Dala.Storage.Files.pick(socket, types: ["image/*", "application/pdf"])
  {:noreply, socket}
end

# Handle result
def handle_info({:files, :picked, items}, socket) do
  # items => [%{path: "...", name: "photo.jpg", mime: "image/jpeg", size: 102400}, ...]
  {:noreply, socket}
end

def handle_info({:files, :cancelled}, socket) do
  {:noreply, socket}
end

def handle_info({:files, :error, reason}, socket) do
  {:noreply, socket}
end
```

## Blobs

Blob references hold binary data in native memory and are released with `Dala.Storage.Blob.release/1`:

```elixir
blob = Dala.Storage.Blob.create(<<1, 2, 3, 4>>, "application/octet-stream")
sliced = Dala.Storage.Blob.slice(blob, 1, 3)
base64 = Dala.Storage.Blob.to_base64(sliced)
{:ok, path} = Dala.Storage.Blob.to_file(sliced, "/tmp/blob.bin")

:ok = Dala.Storage.Blob.release(blob)
:ok = Dala.Storage.Blob.release(sliced)
```

Operations on unknown, released, or out-of-range references return `nil` (slice/base64) or `{:error, :invalid_blob}` (file/release) without crashing.

## Error handling

All fallible operations return `{:ok, value}` or `{:error, reason}` where `reason` is typically a POSIX error atom, `:unknown_location`, `:invalid_path`, or `:not_supported`:

```elixir
case Dala.Storage.read({:documents, "config.json"}) do
  {:ok, content} ->
    Config.parse(content)

  {:error, :enoent} ->
    # File doesn't exist, use defaults
    Config.default()

  {:error, reason} ->
    Logger.error("Failed to read config: #{inspect(reason)}")
    Config.default()
end
```

## Complete example

```elixir
defmodule MyApp do
  alias Dala.Storage

  def save_note(title, body) do
    input = {:documents, "notes/#{title}.txt"}

    with {:ok, _path} <- Storage.write_text(input, body),
         {:ok, info} <- Storage.info(input) do
      {:ok, info}
    end
  end

  def load_notes do
    case Storage.list({:documents, "notes"}) do
      {:ok, paths} ->
        paths
        |> Enum.filter(&(Storage.extension(&1) == ".txt"))
        |> Enum.map(fn path ->
          {:ok, content} = Storage.read_text(path)
          %{name: Path.basename(path), content: content}
        end)

      {:error, _} ->
        []
    end
  end

  def export_note(title, dest) do
    Storage.export({:documents, "notes/#{title}.txt"}, dest)
  end

  def delete_note(title) do
    Storage.delete({:documents, "notes/#{title}.txt"})
  end
end
```

## Related guides

- [data.md](data.md)
- [device_capabilities.md](device_capabilities.md)
- [security.md](security.md)

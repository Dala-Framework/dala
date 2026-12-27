defmodule Dala.Storage do
  @moduledoc """
  App-local file storage.

  Provides the public storage API using named locations instead of raw paths,
  so application code works consistently on iOS, Android, and host/test
  environments.

  `Dala.Storage.Storage` remains the underlying implementation and is kept
  compatible for existing callers.

  ## Locations

    - `:temp`        — ephemeral; may be purged by the OS at any time
    - `:documents`   — persists across app sessions; user-visible on iOS
                       when `UIFileSharingEnabled` is set
    - `:cache`       — persists until OS needs space; not user-visible
    - `:app_support` — persists, hidden from user, backed up on iOS

  Platform modules `Dala.Storage.Apple` and `Dala.Storage.Android` expose
  platform-specific locations and media-library helpers.

  ## Path inputs

  Path-taking operations accept either an absolute path or a
  `{location, relative_path}` tuple. Relative paths are resolved under the
  location root and may not escape it:

      Dala.Storage.write({:documents, "notes/day-1.txt"}, "hello")
      Dala.Storage.read({:documents, "notes/day-1.txt"})

  Whole-location operations (`list/1`, and destination arguments of `copy/2`
  and `move/2`) also accept a location atom.

  ## Host and test fallback

  When the native storage backend is unavailable on a non-device host, core
  locations resolve under `Application.get_env(:dala, :storage_root)`, the
  `DALA_STORAGE_DIR` environment variable, or a temporary directory. On
  devices, unavailable native storage returns structured errors instead of
  writing to a host path.

  ## Results

  Fallible operations return `{:ok, value} | {:error, reason}` where `reason`
  is typically a POSIX error atom, `:unknown_location`, `:invalid_path`, or
  `:not_supported`. `extension/1` is pure, `exists?/1` returns a boolean, and
  the raising `dir/1` variant raises `ArgumentError` for unknown locations and
  `RuntimeError` when a required device location cannot be resolved.
  """

  @type path_input :: String.t() | {atom(), String.t()}

  @doc """
  Resolve a core location atom to an absolute directory path.

  Returns `{:ok, path}` after ensuring the directory exists, or
  `{:error, reason}` for unknown locations or unavailable device storage.
  """
  @spec resolve_dir(atom()) :: {:ok, String.t()} | {:error, term()}
  defdelegate resolve_dir(location), to: Dala.Storage.Storage

  @doc """
  Resolve a core location atom to an absolute directory path, raising on
  unknown or unavailable locations.
  """
  @spec dir(atom()) :: String.t()
  defdelegate dir(location), to: Dala.Storage.Storage

  @doc """
  Safely resolve `relative` under `location`.

  Rejects absolute relative segments, `..` traversal, and NUL bytes with
  `{:error, :invalid_path}`.
  """
  @spec resolve_path(atom(), String.t()) :: {:ok, String.t()} | {:error, term()}
  defdelegate resolve_path(location, relative), to: Dala.Storage.Storage

  @doc "Resolve `location` itself as a path."
  @spec resolve_path(atom()) :: {:ok, String.t()} | {:error, term()}
  defdelegate resolve_path(location), to: Dala.Storage.Storage

  defdelegate list(input), to: Dala.Storage.Storage
  defdelegate stat(input), to: Dala.Storage.Storage
  defdelegate delete(input, opts \\ []), to: Dala.Storage.Storage
  defdelegate copy(src, dest), to: Dala.Storage.Storage
  defdelegate move(src, dest), to: Dala.Storage.Storage
  defdelegate read(input), to: Dala.Storage.Storage
  defdelegate write(input, data), to: Dala.Storage.Storage
  defdelegate extension(input), to: Dala.Storage.Storage
  defdelegate create(input), to: Dala.Storage.Storage
  defdelegate create(input, content), to: Dala.Storage.Storage
  defdelegate update(input, content), to: Dala.Storage.Storage
  defdelegate export(src, dest), to: Dala.Storage.Storage
  defdelegate info(input), to: Dala.Storage.Storage
  defdelegate exists?(input), to: Dala.Storage.Storage
  defdelegate ensure_dir(input), to: Dala.Storage.Storage
  defdelegate size(input), to: Dala.Storage.Storage
  defdelegate append(input, data), to: Dala.Storage.Storage
  defdelegate read_text(input), to: Dala.Storage.Storage
  defdelegate write_text(input, content), to: Dala.Storage.Storage
end

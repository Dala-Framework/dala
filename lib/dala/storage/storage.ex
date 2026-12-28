defmodule Dala.Storage.Storage do
  @compile {:nowarn_undefined, [:Nx]}
  @moduledoc """
  App-local file storage implementation.

  This is the implementation behind `Dala.Storage`; it remains public for
  compatibility with existing callers.

  Basic file operations (`list`, `stat`, `delete`, `copy`, `move`, `read`,
  `write`) are pure `File.*` calls — no NIF overhead except for the initial
  location resolution.

  ## Locations

    - `:temp`        — ephemeral; may be purged by the OS at any time
    - `:documents`   — persists across app sessions; user-visible on iOS
                       when `UIFileSharingEnabled` is set
    - `:cache`       — persists until OS needs space; not user-visible
    - `:app_support` — persists, hidden from user, backed up on iOS

  ## Platform-specific storage

  See `Dala.Storage.Apple` and `Dala.Storage.Android` for saving to the native
  photo/media library and accessing platform-specific directories.

  ## Results

  Operations that can fail return `{:ok, value} | {:error, posix | atom()}`.
  Path inputs accept absolute paths or `{location, relative_path}` tuples.
  `dir/1` raises on an unknown location or an unavailable device location.
  """

  @locations [:temp, :documents, :cache, :app_support]
  @host_subdirs %{
    temp: "tmp",
    documents: "documents",
    cache: "cache",
    app_support: "app_support"
  }

  @type path_input :: String.t() | {atom(), String.t()}

  @doc "Resolve a location atom to its absolute path on the current device."
  @spec dir(atom()) :: String.t()
  def dir(location) when location in @locations do
    case resolve_dir(location) do
      {:ok, path} ->
        path

      {:error, reason} ->
        raise RuntimeError,
              "unable to resolve storage location #{inspect(location)}: #{inspect(reason)}"
    end
  end

  def dir(location) do
    raise ArgumentError,
          "unknown storage location #{inspect(location)}; expected one of #{inspect(@locations)}"
  end

  @doc """
  Resolve a location atom to `{:ok, path}` or `{:error, reason}`.

  On iOS/Android the native storage backend is used. On non-device hosts (and
  when the NIF reports the platform as unknown) locations resolve under a
  host fallback root: `Application.get_env(:dala, :storage_root)`,
  `DALA_STORAGE_DIR`, or `System.tmp_dir!()/dala_storage`.
  """
  @spec resolve_dir(atom()) :: {:ok, String.t()} | {:error, term()}
  def resolve_dir(location) when location in @locations do
    if native_platform() in [:ios, :android] do
      with {:ok, raw_path} <- safe_native_dir(location),
           path = normalize_dir_path(raw_path),
           :ok <- ensure_directory(path) do
        {:ok, path}
      end
    else
      path =
        host_storage_root()
        |> Path.join(Map.fetch!(@host_subdirs, location))
        |> Path.expand()

      with :ok <- ensure_directory(path), do: {:ok, path}
    end
  end

  def resolve_dir(_location), do: {:error, :unknown_location}

  defp normalize_dir_path(path) when is_binary(path) do
    case String.trim_trailing(path, "/") do
      "" -> "/"
      trimmed -> trimmed
    end
  end

  @doc false
  @spec resolve_platform_dir(atom()) :: {:ok, String.t()} | {:error, term()}
  def resolve_platform_dir(location) when is_atom(location) do
    if native_platform() in [:ios, :android] do
      with {:ok, raw_path} <- safe_native_dir(location),
           path = normalize_dir_path(raw_path),
           :ok <- ensure_directory(path) do
        {:ok, path}
      end
    else
      case safe_native_dir(location) do
        {:ok, path} ->
          with :ok <- ensure_directory(path), do: {:ok, path}

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  @doc """
  Safely resolve `relative` under a core location.

  Rejects absolute paths, `..` traversal segments, and NUL bytes with
  `{:error, :invalid_path}`.
  """
  @spec resolve_path(atom(), String.t()) :: {:ok, String.t()} | {:error, term()}
  def resolve_path(location, relative \\ "") do
    cond do
      location not in @locations ->
        {:error, :unknown_location}

      not valid_relative?(relative) ->
        {:error, :invalid_path}

      true ->
        with {:ok, root} <- resolve_dir(location) do
          expanded = Path.expand(relative, root)

          if expanded == root or String.starts_with?(expanded, root <> "/") do
            {:ok, expanded}
          else
            {:error, :invalid_path}
          end
        end
    end
  end

  @doc false
  @spec normalize_path(path_input() | term()) :: {:ok, String.t()} | {:error, term()}
  def normalize_path({location, relative}) when is_atom(location) do
    resolve_path(location, relative)
  end

  def normalize_path(path) when is_binary(path) do
    if String.contains?(path, <<0>>), do: {:error, :invalid_path}, else: {:ok, path}
  end

  def normalize_path(_other), do: {:error, :invalid_path}

  @doc """
  List all files in a location or a path.

  Returns full paths, not just names.
  """
  @spec list(atom() | path_input()) :: {:ok, [String.t()]} | {:error, term()}
  def list(location) when is_atom(location) do
    with {:ok, path} <- resolve_dir(location), do: list(path)
  end

  def list({location, _relative} = input) when is_atom(location) do
    with {:ok, path} <- normalize_path(input), do: list(path)
  end

  def list(path) when is_binary(path) do
    case File.ls(path) do
      {:ok, names} -> {:ok, Enum.map(names, &Path.join(path, &1))}
      error -> error
    end
  end

  def list(_other), do: {:error, :invalid_path}

  @doc """
  Return metadata for a file.

      %{name: "clip.mp4", path: "/…/clip.mp4", size: 204_800,
        modified_at: ~U[2026-04-24 10:00:00Z]}
  """
  @spec stat(path_input()) :: {:ok, map()} | {:error, term()}
  def stat(input) do
    with {:ok, path} <- normalize_path(input) do
      case File.stat(path, time: :posix) do
        {:ok, %File.Stat{size: size, mtime: mtime}} ->
          {:ok,
           %{
             name: Path.basename(path),
             path: path,
             size: size,
             modified_at: DateTime.from_unix!(mtime)
           }}

        error ->
          error
      end
    end
  end

  @doc """
  Delete a file or directory at `input`.

  Use `force: true` to delete non-empty directories.
  Returns `:ok` on success.
  """
  @spec delete(path_input(), keyword()) :: :ok | {:error, term()}
  def delete(input, opts \\ []) do
    with {:ok, path} <- normalize_path(input) do
      case Keyword.get(opts, :force, false) do
        true ->
          case File.rm_rf(path) do
            {:ok, _} -> :ok
            error -> error
          end

        false ->
          File.rm(path)
      end
    end
  end

  @doc """
  Copy `src` to `dest`.

  `dest` may be a location atom (file is placed there keeping its basename),
  a `{location, relative_path}` tuple, or a full path. Creates parent
  directories of `dest` if needed.

  Returns `{:ok, dest_path}` on success.
  """
  @spec copy(path_input(), atom() | path_input()) :: {:ok, String.t()} | {:error, term()}
  def copy(src, dest) do
    with {:ok, src_path} <- normalize_path(src),
         {:ok, dest_path} <- destination_path(dest, src_path),
         :ok <- File.mkdir_p(Path.dirname(dest_path)),
         :ok <- File.cp(src_path, dest_path) do
      {:ok, dest_path}
    end
  end

  @doc """
  Move `src` to `dest`.

  `dest` may be a location atom (file is placed there keeping its basename),
  a `{location, relative_path}` tuple, or a full path. Creates parent
  directories of `dest` if needed.

  Returns `{:ok, dest_path}` on success.
  """
  @spec move(path_input(), atom() | path_input()) :: {:ok, String.t()} | {:error, term()}
  def move(src, dest) do
    with {:ok, src_path} <- normalize_path(src),
         {:ok, dest_path} <- destination_path(dest, src_path),
         :ok <- File.mkdir_p(Path.dirname(dest_path)),
         :ok <- File.rename(src_path, dest_path) do
      {:ok, dest_path}
    end
  end

  @doc "Read a file's contents as a binary."
  @spec read(path_input()) :: {:ok, binary()} | {:error, term()}
  def read(input) do
    with {:ok, path} <- normalize_path(input), do: File.read(path)
  end

  @doc """
  Write `data` to `input`.

  Creates parent directories if they don't exist.
  Returns `{:ok, path}` on success.
  """
  @spec write(path_input(), binary()) :: {:ok, String.t()} | {:error, term()}
  def write(input, data) do
    with {:ok, path} <- normalize_path(input),
         :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(path, data) do
      {:ok, path}
    end
  end

  @doc """
  Return the file extension including the leading dot, or `""` if none.

  No I/O — derived from the filename only.
  """
  @spec extension(path_input()) :: String.t()
  def extension({_location, relative}) when is_binary(relative), do: Path.extname(relative)
  def extension(path) when is_binary(path), do: Path.extname(path)

  def extension(other) do
    raise ArgumentError,
          "expected a path string or {location, relative_path}, got: #{inspect(other)}"
  end

  @doc """
  Create a new empty file at `input`.

  Creates parent directories if they don't exist.
  Returns `{:ok, path}` on success.
  """
  @spec create(path_input()) :: {:ok, String.t()} | {:error, term()}
  def create(input) do
    with {:ok, path} <- normalize_path(input),
         :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.touch(path) do
      {:ok, path}
    end
  end

  @doc """
  Create a new file at `input` with the given `content`.

  Creates parent directories if they don't exist.
  Returns `{:ok, path}` on success.
  """
  @spec create(path_input(), binary()) :: {:ok, String.t()} | {:error, term()}
  def create(input, content) when is_binary(content) do
    with {:ok, path} <- normalize_path(input),
         :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(path, content) do
      {:ok, path}
    end
  end

  @doc """
  Update the contents of an existing file at `input`.

  Returns `{:ok, path}` on success. Returns `{:error, :enoent}` if the file
  doesn't exist.
  """
  @spec update(path_input(), binary()) :: {:ok, String.t()} | {:error, term()}
  def update(input, content) when is_binary(content) do
    with {:ok, path} <- normalize_path(input) do
      case File.exists?(path) do
        true ->
          with :ok <- File.write(path, content), do: {:ok, path}

        false ->
          {:error, :enoent}
      end
    end
  end

  @doc """
  Export a file to a destination path.

  Creates parent directories of `dest` if needed.
  Returns `{:ok, dest_path}` on success.
  """
  @spec export(path_input(), path_input()) :: {:ok, String.t()} | {:error, term()}
  def export(src, dest) do
    with {:ok, src_path} <- normalize_path(src),
         {:ok, dest_path} <- normalize_path(dest),
         :ok <- File.mkdir_p(Path.dirname(dest_path)),
         :ok <- File.cp(src_path, dest_path) do
      {:ok, dest_path}
    end
  end

  @doc """
  Return detailed file information.

  Returns a map with `:name`, `:path`, `:size`, `:modified_at`, `:type`,
  and `:extension`.
  """
  @spec info(path_input()) :: {:ok, map()} | {:error, term()}
  def info(input) do
    with {:ok, path} <- normalize_path(input) do
      case File.stat(path, time: :posix) do
        {:ok, %File.Stat{size: size, mtime: mtime, type: type}} ->
          {:ok,
           %{
             name: Path.basename(path),
             path: path,
             size: size,
             modified_at: DateTime.from_unix!(mtime),
             type: type,
             extension: Path.extname(path)
           }}

        error ->
          error
      end
    end
  end

  @doc """
  Check if a file or directory exists at `input`.
  """
  @spec exists?(path_input()) :: boolean()
  def exists?(input) do
    case normalize_path(input) do
      {:ok, path} -> File.exists?(path)
      {:error, _} -> false
    end
  end

  @doc """
  Ensure the parent directory for `input` exists, creating it if necessary.

  Returns `:ok` on success.
  """
  @spec ensure_dir(path_input()) :: :ok | {:error, term()}
  def ensure_dir(input) do
    with {:ok, path} <- normalize_path(input), do: File.mkdir_p(Path.dirname(path))
  end

  @doc """
  Return the file size in bytes, or `{:error, reason}` if the file doesn't exist.
  """
  @spec size(path_input()) :: {:ok, non_neg_integer()} | {:error, term()}
  def size(input) do
    with {:ok, path} <- normalize_path(input) do
      case File.stat(path) do
        {:ok, %File.Stat{size: size}} -> {:ok, size}
        error -> error
      end
    end
  end

  @doc """
  Append `data` to the end of a file.

  Creates parent directories and the file if they don't exist.
  Returns `{:ok, path}` on success.
  """
  @spec append(path_input(), binary()) :: {:ok, String.t()} | {:error, term()}
  def append(input, data) when is_binary(data) do
    with {:ok, path} <- normalize_path(input),
         :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(path, data, [:append]) do
      {:ok, path}
    end
  end

  @doc """
  Read a file and return its contents as a string.
  """
  @spec read_text(path_input()) :: {:ok, String.t()} | {:error, term()}
  def read_text(input) do
    with {:ok, path} <- normalize_path(input), do: File.read(path)
  end

  @doc """
  Write `content` to a file as text.

  Creates parent directories if they don't exist.
  Returns `{:ok, path}` on success.
  """
  @spec write_text(path_input(), String.t()) :: {:ok, String.t()} | {:error, term()}
  def write_text(input, content) when is_binary(content) do
    with {:ok, path} <- normalize_path(input),
         :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(path, content) do
      {:ok, path}
    end
  end

  # ── Internal helpers ───────────────────────────────────────────────────────

  defp destination_path(location, src_path) when is_atom(location) do
    with {:ok, dir} <- resolve_dir(location) do
      {:ok, Path.join(dir, Path.basename(src_path))}
    end
  end

  defp destination_path(dest, _src_path), do: normalize_path(dest)

  defp valid_relative?(relative) when is_binary(relative) do
    not String.contains?(relative, <<0>>) and
      not drive_absolute?(relative) and
      Path.type(relative) == :relative and
      not String.starts_with?(relative, ["/", "\\"]) and
      not Enum.any?(Path.split(relative), &(&1 == ".."))
  end

  defp valid_relative?(_relative), do: false

  defp drive_absolute?(<<drive, ?:, _::binary>>) when drive in ?a..?z or drive in ?A..?Z,
    do: true

  defp drive_absolute?(_relative), do: false

  defp ensure_directory(path) do
    case File.mkdir_p(path) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp native_module do
    Application.get_env(:dala, :storage_native_module, Dala.Platform.Native)
  end

  defp native_platform do
    try do
      case native_module().platform() do
        platform when platform in [:ios, :android] -> platform
        _ -> :unknown
      end
    rescue
      _ -> :unknown
    catch
      _, _ -> :unknown
    end
  end

  defp safe_native_dir(location) do
    try do
      case native_module().storage_dir(Atom.to_string(location)) do
        path when is_binary(path) ->
          {:ok, path}

        iodata when is_list(iodata) ->
          try do
            {:ok, IO.iodata_to_binary(iodata)}
          rescue
            _ -> {:error, :not_supported}
          end

        {:error, reason} ->
          {:error, normalize_native_error(reason)}

        _other ->
          {:error, :not_supported}
      end
    rescue
      _ -> {:error, :not_supported}
    catch
      _, _ -> {:error, :not_supported}
    end
  end

  defp normalize_native_error(reason)
       when reason in [:not_supported, :nif_not_loaded, :enotsup, :operation_failed],
       do: :not_supported

  defp normalize_native_error(reason) when is_atom(reason), do: reason
  defp normalize_native_error(_reason), do: :not_supported

  defp host_storage_root do
    case Application.get_env(:dala, :storage_root) do
      root when is_binary(root) and root != "" ->
        root

      _ ->
        case System.get_env("DALA_STORAGE_DIR") do
          root when is_binary(root) and root != "" -> root
          _ -> Path.join(System.tmp_dir!(), "dala_storage")
        end
    end
  end
end

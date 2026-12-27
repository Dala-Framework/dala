defmodule Dala.Storage.Android do
  @compile {:nowarn_undefined, [:Nx]}
  @moduledoc """
  Android-specific storage locations and MediaStore integration.

  ## External files directory

  `external_files_dir/1` returns the app's scoped directory on external
  storage (`getExternalFilesDir`). This is visible to the user via a file
  manager or USB, but scoped to the app — no `WRITE_EXTERNAL_STORAGE`
  permission required. Returns `nil` if external storage is unavailable.

  Common type atoms: `:documents`, `:pictures`, `:movies`, `:music`,
  `:downloads`, `:dcim`. Maps to `Environment.DIRECTORY_*` constants.

  ## MediaStore

  `save_to_media_store/3` inserts a file into the Android media library
  so it appears in the Gallery, Music, or Files app. It is asynchronous —
  the result arrives via `handle_info`:

      handle_info({:storage, :saved_to_library, path}, socket)
      handle_info({:storage, :error, :save_to_library, reason}, socket)

  `type` is `:image`, `:video`, or `:audio`. On API 29+ no permission is
  needed for files the app created. On API 28 and below,
  `WRITE_EXTERNAL_STORAGE` is required — add it via:

      mix dala.enable media_store
  """

  @doc """
  Return the app's scoped external storage directory for `type`.

  Returns `nil` if external storage is not available on this device.
  """
  @spec external_files_dir(atom()) :: String.t() | nil
  def external_files_dir(type \\ :documents) when is_atom(type) do
    try do
      case Dala.Platform.Native.storage_external_files_dir(Atom.to_string(type)) do
        path when is_binary(path) ->
          path

        path when is_list(path) ->
          try do
            IO.iodata_to_binary(path)
          rescue
            _ -> nil
          end

        _other ->
          nil
      end
    rescue
      _ -> nil
    catch
      _, _ -> nil
    end
  end

  @doc """
  Save a file to the MediaStore so it appears in the system Gallery,
  Music, or Files app.

  `type` is `:image`, `:video`, `:audio`, or `:auto` (infers from extension).
  Results arrive asynchronously for the calling screen:
  `{:storage, :saved_to_library, path}` or
  `{:storage, :error, :save_to_library, reason}`.
  """
  @spec save_to_media_store(Dala.Socket.t(), String.t(), atom()) :: Dala.Socket.t()
  def save_to_media_store(socket, path, type \\ :auto)
      when is_binary(path) and is_atom(type) do
    Dala.Storage.Async.save_to_media_store(path, Atom.to_string(type))
    socket
  end
end

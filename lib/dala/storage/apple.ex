defmodule Dala.Storage.Apple do
  @compile {:nowarn_undefined, [:Nx]}
  @moduledoc """
  iOS-specific storage locations and media library integration.

  ## Locations

  All locations from `Dala.Storage` plus:

    - `:icloud` — iCloud Drive container for this app; `nil` if iCloud is
                  unavailable or the user has not signed in

  ## File sharing

  `Documents/` is user-visible in the Files app only when
  `UIFileSharingEnabled` is set in your `Info.plist`. Run:

      mix dala.enable file_sharing

  to add that key. Without it, `dir(:documents)` still works but the
  directory is invisible outside the app.

  ## Photo library

  `save_to_photo_library/2` saves any image or video file to the user's
  Camera Roll. It is asynchronous — the result arrives via `handle_info`:

      handle_info({:storage, :saved_to_library, path}, socket)
      handle_info({:storage, :error, :save_to_library, reason}, socket)

  Requires `NSPhotoLibraryAddUsageDescription` in `Info.plist`:

      mix dala.enable photo_library
  """

  @doc """
  Resolve a location atom to its absolute path.

  Returns `nil` for `:icloud` when iCloud is unavailable or when the platform
  storage backend cannot resolve the location.
  """
  @spec dir(atom()) :: String.t() | nil
  def dir(:icloud) do
    case Dala.Storage.Storage.resolve_platform_dir(:icloud) do
      {:ok, path} -> path
      {:error, _reason} -> nil
    end
  end

  def dir(location) when location in [:temp, :documents, :cache, :app_support] do
    case Dala.Storage.Storage.resolve_dir(location) do
      {:ok, path} -> path
      {:error, _reason} -> nil
    end
  end

  def dir(_location), do: nil

  @doc """
  Save a file to the user's Camera Roll (photo library).

  Type (`:image` or `:video`) is inferred from the file extension.
  Results arrive asynchronously for the calling screen:
  `{:storage, :saved_to_library, path}` or
  `{:storage, :error, :save_to_library, reason}`.
  """
  @spec save_to_photo_library(Dala.Socket.t(), String.t()) :: Dala.Socket.t()
  def save_to_photo_library(socket, path) when is_binary(path) do
    Dala.Storage.Async.save_to_photo_library(path)
    socket
  end
end

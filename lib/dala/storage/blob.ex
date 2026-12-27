defmodule Dala.Storage.Blob do
  @moduledoc """
  Binary data handling via blob references.

  Blobs are stored in native memory and referenced by an opaque handle. Call
  `release/1` when finished so native memory can be reclaimed.

  ## Examples

      # Create a blob from binary data
      blob_ref = Dala.Storage.Blob.create(<<1, 2, 3>>, "application/octet-stream")

      # Slice a blob
      sliced = Dala.Storage.Blob.slice(blob_ref, 0, 2)

      # Convert to base64
      base64 = Dala.Storage.Blob.to_base64(blob_ref)

      # Save to file
      {:ok, path} = Dala.Storage.Blob.to_file(blob_ref, "/tmp/blob.bin")

      # Release native memory
      :ok = Dala.Storage.Blob.release(blob_ref)
  """

  @doc """
  Create a blob from binary data.

  `type` is the MIME type (default: `"application/octet-stream"`).
  Returns an opaque blob reference.
  """
  @spec create(binary(), String.t()) :: term()
  def create(data, type \\ "application/octet-stream") when is_binary(data) and is_binary(type) do
    Dala.Platform.Native.blob_create(data, type)
  end

  @doc """
  Slice a blob from `start_pos` to `end_pos`.

  Returns a new blob reference, or `nil` when the reference is invalid/released
  or the range is out of bounds.
  """
  @spec slice(term(), non_neg_integer(), non_neg_integer()) :: term() | nil
  def slice(blob_ref, start_pos, end_pos) do
    Dala.Platform.Native.blob_slice(blob_ref, start_pos, end_pos)
  end

  @doc "Convert a blob to a base64-encoded string. Returns `nil` if the blob is invalid or released."
  @spec to_base64(term()) :: String.t() | nil
  def to_base64(blob_ref) do
    Dala.Platform.Native.blob_to_base64(blob_ref)
  end

  @doc "Save blob contents to a file at the given path."
  @spec to_file(term(), String.t()) :: {:ok, String.t()} | {:error, :invalid_blob | :io_error}
  def to_file(blob_ref, path) when is_binary(path) do
    Dala.Platform.Native.blob_to_file(blob_ref, path)
  end

  @doc """
  Release a blob reference and reclaim its native memory.

  Returns `:ok` when released, or `{:error, :invalid_blob}` for an unknown or
  already-released reference.
  """
  @spec release(term()) :: :ok | {:error, :invalid_blob}
  def release(blob_ref) do
    Dala.Platform.Native.blob_release(blob_ref)
  end
end

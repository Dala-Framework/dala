defmodule Dala.Storage.AsyncBlobTest do
  use ExUnit.Case, async: false

  alias Dala.Storage.Android
  alias Dala.Storage.Apple
  alias Dala.Storage.Blob
  alias Dala.Storage.Files

  defmodule FakeAsyncNative do
    def files_pick(_json, caller) do
      send(
        caller,
        {:files, :picked,
         [%{path: "/tmp/picked.pdf", name: "picked.pdf", mime: "application/pdf", size: 12}]}
      )

      :ok
    end

    def storage_save_to_photo_library(path, caller) do
      send(caller, {:storage, :saved_to_library, path})
      :ok
    end

    def storage_save_to_media_store(path, "image", caller) do
      send(caller, {:storage, :saved_to_library, path})
      :ok
    end

    def storage_save_to_media_store(_path, _type, _caller), do: {:error, :not_supported}
  end

  defmodule ErrorAsyncNative do
    def files_pick(_json, _caller), do: {:error, :not_supported}
    def storage_save_to_photo_library(_path, _caller), do: {:error, :not_supported}

    def storage_save_to_media_store(_path, _type, _caller) do
      raise "backend unavailable"
    end
  end

  setup do
    previous = Application.get_env(:dala, :storage_async_native)
    socket = %Dala.Socket{}

    on_exit(fn ->
      case previous do
        nil -> Application.delete_env(:dala, :storage_async_native)
        value -> Application.put_env(:dala, :storage_async_native, value)
      end
    end)

    %{socket: socket}
  end

  describe "async storage delivery" do
    test "file picker delivers picked items to the caller and returns the socket", %{
      socket: socket
    } do
      Application.put_env(:dala, :storage_async_native, FakeAsyncNative)

      assert Files.pick(socket, types: ["application/pdf"]) == socket
      assert_receive {:files, :picked, [%{path: "/tmp/picked.pdf", name: "picked.pdf"}]}
    end

    test "photo library and media store saves deliver success messages", %{socket: socket} do
      Application.put_env(:dala, :storage_async_native, FakeAsyncNative)

      assert Apple.save_to_photo_library(socket, "/tmp/photo.jpg") == socket
      assert_receive {:storage, :saved_to_library, "/tmp/photo.jpg"}

      assert Android.save_to_media_store(socket, "/tmp/image.jpg", :image) == socket
      assert_receive {:storage, :saved_to_library, "/tmp/image.jpg"}
    end

    test "media store rejects unsupported types with documented error message", %{socket: socket} do
      Application.put_env(:dala, :storage_async_native, FakeAsyncNative)

      assert Android.save_to_media_store(socket, "/tmp/file.bin", :audio) == socket
      assert_receive {:storage, :error, :save_to_library, :not_supported}
    end

    test "unavailable or failing backends deliver errors instead of crashing", %{socket: socket} do
      Application.put_env(:dala, :storage_async_native, ErrorAsyncNative)

      assert Files.pick(socket) == socket
      assert_receive {:files, :error, :not_supported}

      assert Apple.save_to_photo_library(socket, "/tmp/photo.jpg") == socket
      assert_receive {:storage, :error, :save_to_library, :not_supported}

      assert Android.save_to_media_store(socket, "/tmp/image.jpg", :image) == socket
      assert_receive {:storage, :error, :save_to_library, :error}
    end
  end

  describe "blob lifecycle" do
    test "create, slice, encode, write, and release" do
      path = Path.join(System.tmp_dir!(), "dala_blob_#{System.unique_integer([:positive])}.bin")
      on_exit(fn -> File.rm(path) end)

      blob = Blob.create(<<1, 2, 3, 4>>, "application/octet-stream")
      sliced = Blob.slice(blob, 1, 3)

      assert is_integer(blob)
      assert is_integer(sliced)
      assert Blob.to_base64(sliced) == Base.encode64(<<2, 3>>)
      assert {:ok, ^path} = Blob.to_file(sliced, path)
      assert File.read!(path) == <<2, 3>>

      assert :ok = Blob.release(blob)
      assert :ok = Blob.release(sliced)
    end

    test "invalid and released references fail safely" do
      path =
        Path.join(
          System.tmp_dir!(),
          "dala_blob_invalid_#{System.unique_integer([:positive])}.bin"
        )

      on_exit(fn -> File.rm(path) end)

      blob = Blob.create(<<1, 2, 3>>, "application/octet-stream")
      assert :ok = Blob.release(blob)
      assert {:error, :invalid_blob} = Blob.release(blob)

      assert Blob.slice(blob, 0, 1) == nil
      assert Blob.to_base64(blob) == nil
      assert {:error, :invalid_blob} = Blob.to_file(blob, path)

      assert Blob.slice(999_999, 0, 1) == nil
      assert Blob.slice("not-a-ref", 0, 1) == nil
      assert Blob.to_base64("not-a-ref") == nil
      assert {:error, :invalid_blob} = Blob.to_file("not-a-ref", path)
      refute File.exists?(path)
    end

    test "out of range slices return nil" do
      blob = Blob.create(<<1, 2, 3>>, "application/octet-stream")
      on_exit(fn -> Blob.release(blob) end)

      assert Blob.slice(blob, 0, 99) == nil
      assert Blob.slice(blob, -1, 1) == nil
      assert Blob.slice(blob, 2, 1) == nil
    end
  end
end

defmodule Dala.Storage.LocationTest do
  use ExUnit.Case, async: false

  alias Dala.Storage
  alias Dala.Storage.Storage

  defmodule UnavailableDeviceNative do
    def platform, do: :ios
    def storage_dir(_location), do: {:error, "operation failed"}
  end

  defmodule TrailingSlashNative do
    def platform, do: :ios

    def storage_dir(location),
      do: Path.join(System.tmp_dir!(), "dala_trailing_#{location}") <> "/"
  end

  setup do
    tmp_dir =
      Path.join(
        System.tmp_dir!(),
        "dala_storage_location_test_#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(tmp_dir)
    previous_root = Application.get_env(:dala, :storage_root)
    previous_native = Application.get_env(:dala, :storage_native_module)
    previous_env = System.get_env("DALA_STORAGE_DIR")

    Application.put_env(:dala, :storage_root, tmp_dir)
    Application.delete_env(:dala, :storage_native_module)
    System.delete_env("DALA_STORAGE_DIR")

    on_exit(fn ->
      File.rm_rf!(tmp_dir)

      restore_env(:storage_root, previous_root)
      restore_env(:storage_native_module, previous_native)
      restore_system_env(previous_env)
    end)

    %{root: tmp_dir}
  end

  defp restore_env(key, nil), do: Application.delete_env(:dala, key)
  defp restore_env(key, value), do: Application.put_env(:dala, key, value)

  defp restore_system_env(nil), do: System.delete_env("DALA_STORAGE_DIR")
  defp restore_system_env(value), do: System.put_env("DALA_STORAGE_DIR", value)

  describe "Dala.Storage facade" do
    test "delegates documented operations and resolves locations", %{root: root} do
      assert {:ok, documents} = Storage.resolve_dir(:documents)
      assert documents == Path.join(root, "documents")
      assert File.dir?(documents)

      assert {:ok, path} = Storage.write({:documents, "notes/a.txt"}, "hello")
      assert path == Path.join(documents, "notes/a.txt")
      assert {:ok, "hello"} = Storage.read({:documents, "notes/a.txt"})
      assert {:ok, [^path]} = Storage.list({:documents, "notes"})
      assert Storage.exists?({:documents, "notes/a.txt"})
      assert {:ok, 5} = Storage.size({:documents, "notes/a.txt"})
      assert {:ok, %{extension: ".txt"}} = Storage.info({:documents, "notes/a.txt"})
      assert :ok = Storage.delete({:documents, "notes/a.txt"})
      refute Storage.exists?({:documents, "notes/a.txt"})
    end

    test "resolves whole-location operations and destination atoms", %{root: root} do
      assert {:ok, _} = Storage.write({:documents, "source.txt"}, "data")

      assert {:ok, copied} =
               Storage.copy({:documents, "source.txt"}, {:cache, "copies/copied.txt"})

      assert copied == Path.join([root, "cache", "copies", "copied.txt"])
      assert File.read!(copied) == "data"

      assert {:ok, moved} = Storage.move({:cache, "copies/copied.txt"}, :documents)
      assert moved == Path.join([root, "documents", "copied.txt"])
      assert File.exists?(moved)
    end
  end

  describe "location errors" do
    test "unknown locations are structured and raising dir/1 is clear" do
      assert {:error, :unknown_location} = Storage.resolve_dir(:nowhere)
      assert {:error, :unknown_location} = Storage.resolve_path(:nowhere, "x.txt")
      assert {:error, :unknown_location} = Storage.write({:nowhere, "x.txt"}, "x")

      error = assert_raise ArgumentError, fn -> Storage.dir(:nowhere) end
      assert error.message =~ "unknown storage location"
    end

    test "normalizes native storage dirs with a trailing slash", %{root: _root} do
      Application.put_env(:dala, :storage_native_module, TrailingSlashNative)

      assert {:ok, dir} = Storage.resolve_dir(:documents)
      refute String.ends_with?(dir, "/")
      assert {:ok, file} = Storage.resolve_path(:documents, "note.txt")
      assert file == Path.join(dir, "note.txt")
    end

    test "invalid relative paths are rejected without touching files", %{root: root} do
      outside = Path.join(root, "outside.txt")

      for invalid <- ["../outside.txt", "/etc/passwd", "a/../../outside.txt", "bad\0name"] do
        assert {:error, :invalid_path} = Storage.resolve_path(:documents, invalid)
        assert {:error, :invalid_path} = Storage.write({:documents, invalid}, "no")
      end

      assert {:error, :invalid_path} = Storage.resolve_path(:documents, 123)
      assert {:error, :invalid_path} = Storage.write({:documents, 123}, "no")
      refute File.exists?(outside)
    end
  end

  describe "host fallback" do
    test "uses DALA_STORAGE_DIR when :storage_root is not configured" do
      Application.delete_env(:dala, :storage_root)

      env_root =
        Path.join(System.tmp_dir!(), "dala_env_storage_#{System.unique_integer([:positive])}")

      System.put_env("DALA_STORAGE_DIR", env_root)
      on_exit(fn -> File.rm_rf!(env_root) end)

      assert {:ok, temp} = Storage.resolve_dir(:temp)
      assert temp == Path.join(env_root, "tmp")
      assert File.dir?(temp)
      assert {:ok, _} = Storage.write({:temp, "file.txt"}, "data")
    end

    test "unavailable device storage returns structured errors", %{root: _root} do
      Application.put_env(:dala, :storage_native_module, UnavailableDeviceNative)

      assert {:error, :not_supported} = Storage.resolve_dir(:documents)
      assert {:error, :not_supported} = Storage.write({:documents, "x.txt"}, "x")

      assert_raise RuntimeError, ~r/unable to resolve storage location/, fn ->
        Storage.dir(:documents)
      end
    end
  end

  describe "path input helpers" do
    test "writes create missing parent directories", %{root: root} do
      assert {:ok, path} = Storage.write({:cache, "nested/dir/file.bin"}, <<1, 2>>)
      assert path == Path.join([root, "cache", "nested", "dir", "file.bin"])
      assert File.read!(path) == <<1, 2>>
    end

    test "updates return enoent for missing tuple files" do
      assert {:error, :enoent} = Storage.update({:documents, "missing.txt"}, "new")
    end

    test "ensure_dir resolves location tuples" do
      assert :ok = Storage.ensure_dir({:documents, "nested/file.txt"})
      assert File.dir?(Storage.resolve_path(:documents, "nested") |> elem(1))
    end
  end
end

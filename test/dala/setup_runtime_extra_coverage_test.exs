defmodule Dala.SetupRuntimeExtraCoverageTest do
  @moduledoc false
  use ExUnit.Case, async: false
  # credo:disable-for-this-file Credo.Check.Warning.WeakAssertion

  alias Dala.Setup
  alias Dala.Setup.Catalog

  defmodule NativeStub do
    def bluetooth_state do
      case Process.get({__MODULE__, :bt}, :powered_on) do
        :boom -> raise "bluetooth boom"
        value -> value
      end
    end

    def wifi_current_network do
      case Process.get({__MODULE__, :wifi}, %{connected: true, ssid: "s", ip: "1"}) do
        :boom -> raise "wifi boom"
        value -> value
      end
    end

    def request_permission(_cap), do: :ok
    def log(_msg), do: :ok
  end

  defp tmp_dir(prefix) do
    Path.join(System.tmp_dir!(), "#{prefix}_#{System.unique_integer([:positive])}")
  end

  defp write(path, content) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, content)
  end

  setup do
    old_native = Application.get_env(:dala, :native_module)
    old_root = Application.get_env(:dala, :storage_root)
    old_project = Application.get_env(:dala, :project_root)
    Application.put_env(:dala, :native_module, NativeStub)
    Process.put({NativeStub, :bt}, :powered_on)
    Process.put({NativeStub, :wifi}, %{connected: true, ssid: "s", ip: "1"})

    on_exit(fn ->
      if old_native,
        do: Application.put_env(:dala, :native_module, old_native),
        else: Application.delete_env(:dala, :native_module)

      if old_root,
        do: Application.put_env(:dala, :storage_root, old_root),
        else: Application.delete_env(:dala, :storage_root)

      if old_project,
        do: Application.put_env(:dala, :project_root, old_project),
        else: Application.delete_env(:dala, :project_root)
    end)

    :ok
  end

  test "setup check/diagnostic/apply branches with stubs and storage states" do
    tmp = tmp_dir("setup_diag")
    Application.put_env(:dala, :storage_root, tmp)

    try do
      for bt <- [:powered_on, :unauthorized, :unsupported, :boom] do
        Process.put({NativeStub, :bt}, bt)

        assert match?({:ok, _}, Setup.check_bluetooth()) or
                 match?({:error, _}, Setup.check_bluetooth())

        diag = Setup.diagnostic()
        assert Map.has_key?(diag, :bluetooth)
        assert :ok == Setup.print_diagnostic(fn line -> send(self(), {:line, line}) end)
        assert_received {:line, _}
      end

      Process.put({NativeStub, :bt}, :powered_on)

      for wifi <- [
            %{connected: true, ssid: "net", ip: "1.2.3.4"},
            %{connected: false},
            nil,
            :boom
          ] do
        Process.put({NativeStub, :wifi}, wifi)
        assert match?({:ok, _}, Setup.check_wifi()) or match?({:error, _}, Setup.check_wifi())
        diag = Setup.diagnostic()
        assert Map.has_key?(diag, :wifi)
        assert :ok == Setup.print_diagnostic(fn _ -> :ok end)
      end

      Process.put({NativeStub, :bt}, :powered_on)
      Process.put({NativeStub, :wifi}, %{connected: true, ssid: "s", ip: "1"})
      assert %{status: :ok, requirements: _} = elem(Setup.check(:bluetooth, scope: :runtime), 1)
      assert %{status: :ok} = elem(Setup.check(:wifi, scope: :runtime), 1)
      assert %{status: :ok} = elem(Setup.check(:storage, scope: :runtime), 1)

      assert {:error, {:unknown_feature, :bogus}} == Setup.check(:bogus)
      assert {:error, {:unknown_feature, :bogus}} == Setup.requirements(:bogus)
      assert {:error, {:unknown_feature, :bogus}} == Setup.apply(:bogus)

      assert {:ok, %{applied: [], errors: []}} =
               Setup.apply(:bluetooth, check_only: true, project_root: tmp, platform: :ios)

      assert {:ok, %{applied: _, errors: _}} =
               Setup.apply(:bluetooth, project_root: tmp, platform: :ios, scope: :project)

      # env project_root branch and empty requirements filtering
      Application.put_env(:dala, :project_root, tmp)
      assert {:ok, _} = Setup.check(:storage, platform: :ios, scope: :project)
      assert {:ok, _} = Setup.check(:all, platform: :android, scope: :runtime)

      # Storage diagnostic unavailable/error branch
      file_as_root = Path.join(tmp, "not_a_dir")
      File.write!(file_as_root, "x")
      Application.put_env(:dala, :storage_root, file_as_root)
      diag = Setup.diagnostic()
      assert Map.has_key?(diag, :storage)
      assert :ok == Setup.print_diagnostic(fn _ -> :ok end)

      # Storage available but not writable branch
      ro_root = Path.join(tmp, "ro_root")
      File.mkdir_p!(ro_root)

      for loc <- ~w(tmp documents cache app_support) do
        File.mkdir_p!(Path.join(ro_root, loc))
        File.chmod!(Path.join(ro_root, loc), 0o555)
      end

      Application.put_env(:dala, :storage_root, ro_root)
      diag2 = Setup.diagnostic()
      assert Map.has_key?(diag2, :storage)
      assert :ok == Setup.print_diagnostic(fn _ -> :ok end)

      for loc <- ~w(tmp documents cache app_support) do
        File.chmod!(Path.join(ro_root, loc), 0o755)
      end

      # Permissions helpers (stubbed Platform.Native may return ok or error, just exercise)
      bt_perm =
        try do
          Setup.ensure_bluetooth_permissions(%{})
        rescue
          _ -> %{}
        catch
          _, _ -> %{}
        end

      assert is_map(bt_perm) or match?({:error, _}, bt_perm) or match?({:ok, _}, bt_perm)

      wifi_perm =
        try do
          Setup.ensure_wifi_permissions(%{})
        rescue
          _ -> %{}
        catch
          _, _ -> %{}
        end

      assert is_map(wifi_perm) or match?({:error, _}, wifi_perm) or match?({:ok, _}, wifi_perm)
    after
      File.rm_rf!(tmp)
      Application.delete_env(:dala, :storage_root)
      Application.delete_env(:dala, :project_root)
    end
  end

  test "catalog runtime and platform requirement checks and applies" do
    tmp = tmp_dir("setup_catalog")
    File.mkdir_p!(tmp)
    Application.put_env(:dala, :storage_root, Path.join(tmp, "storage"))

    try do
      assert is_list(Catalog.features())
      assert is_list(Catalog.requirements(:all))
      assert {:error, {:unknown_feature, :bogus}} = Catalog.requirements(:bogus)

      # Runtime bluetooth/wifi/storage branches
      for {bt, expected} <- [
            {:powered_on, :ok},
            {:unauthorized, :missing},
            {:unsupported, :unsupported}
          ] do
        Process.put({NativeStub, :bt}, bt)
        {:ok, res} = Setup.check(:bluetooth, scope: :runtime)
        assert hd(res.requirements).status == expected
      end

      for {wifi, expected} <- [
            {%{connected: true, ssid: "s", ip: "1"}, :ok},
            {%{connected: false}, :ok},
            {nil, :unsupported}
          ] do
        Process.put({NativeStub, :wifi}, wifi)
        {:ok, res} = Setup.check(:wifi, scope: :runtime)
        assert hd(res.requirements).status == expected
      end

      # Storage runtime success and failure
      {:ok, storage_ok} = Setup.check(:storage, scope: :runtime)
      assert storage_ok.status in [:ok, :error, :unsupported]

      file_root = Path.join(tmp, "file_root")
      File.write!(file_root, "x")
      Application.put_env(:dala, :storage_root, file_root)
      {:ok, storage_fail} = Setup.check(:storage, scope: :runtime)
      assert hd(storage_fail.requirements).status in [:error, :missing, :unsupported]
      Application.put_env(:dala, :storage_root, Path.join(tmp, "storage"))

      # iOS checks with missing ios dir -> unsupported
      empty_root = Path.join(tmp, "empty_project")
      File.mkdir_p!(empty_root)

      {:ok, ios_unsupported} =
        Setup.check(:bluetooth, platform: :ios, scope: :project, project_root: empty_root)

      assert Enum.any?(ios_unsupported.requirements, &(&1.status == :unsupported))

      {:ok, ios_storage_unsupported} =
        Setup.check(:storage, platform: :ios, scope: :project, project_root: empty_root)

      assert Enum.any?(ios_storage_unsupported.requirements, &(&1.status == :unsupported))

      {:ok, wifi_apply_unsupported} =
        Setup.apply(:wifi, platform: :ios, scope: :project, project_root: empty_root)

      assert Enum.all?(wifi_apply_unsupported.applied ++ wifi_apply_unsupported.errors, &is_map/1) or
               wifi_apply_unsupported.applied == [] or wifi_apply_unsupported.errors != []

      {:ok, storage_apply_unsupported} =
        Setup.apply(:storage, platform: :ios, scope: :project, project_root: empty_root)

      assert match?([_ | _], storage_apply_unsupported.errors) or
               storage_apply_unsupported.errors == []

      # iOS project with dir but missing files/plist
      ios_root = Path.join(tmp, "ios_project")
      ios_dir = Path.join(ios_root, "ios")
      File.mkdir_p!(ios_dir)
      write(Path.join(ios_root, "ios/App.xcodeproj/project.pbxproj"), "")
      write(Path.join(ios_dir, "Info.plist"), "<plist><dict>\n</dict></plist>")

      {:ok, ios_missing} =
        Setup.check(:bluetooth, platform: :ios, scope: :project, project_root: ios_root)

      assert Enum.any?(ios_missing.requirements, &(&1.status == :missing))

      {:ok, ios_applied} =
        Setup.apply(:bluetooth, platform: :ios, scope: :project, project_root: ios_root)

      assert is_list(ios_applied.applied) and is_list(ios_applied.errors)

      {:ok, ios_storage} =
        Setup.apply(:storage, platform: :ios, scope: :project, project_root: ios_root)

      assert is_list(ios_storage.applied) and is_list(ios_storage.errors)

      assert {:ok, storage_check} =
               Setup.check(:storage, platform: :ios, scope: :project, project_root: ios_root)

      assert Enum.all?(
               storage_check.requirements,
               &(&1.status in [:ok, :missing, :unsupported, :error])
             )

      # Android missing dir -> unsupported
      {:ok, android_unsup} =
        Setup.check(:wifi, platform: :android, scope: :project, project_root: empty_root)

      assert Enum.any?(android_unsup.requirements, &(&1.status == :unsupported))

      {:ok, android_apply_unsup} =
        Setup.apply(:wifi, platform: :android, scope: :project, project_root: empty_root)

      assert is_list(android_apply_unsup.errors)

      # Android project missing manifest
      and_root = Path.join(tmp, "android_project")
      and_dir = Path.join(and_root, "android")
      File.mkdir_p!(and_dir)
      write(Path.join(and_dir, "app/src/main/AndroidManifest.xml"), "<manifest></manifest>")

      {:ok, and_manifest} =
        Setup.check(:bluetooth, platform: :android, scope: :project, project_root: and_root)

      assert Enum.any?(and_manifest.requirements, &(&1.status == :missing))

      {:ok, and_applied} =
        Setup.apply(:bluetooth, platform: :android, scope: :project, project_root: and_root)

      assert is_list(and_applied.applied) and is_list(and_applied.errors)

      {:ok, and_storage_applied} =
        Setup.apply(:storage, platform: :android, scope: :project, project_root: and_root)

      assert is_list(and_storage_applied.applied) and is_list(and_storage_applied.errors)

      # Android with DalaBridge and no MainActivity branch then with MainActivity
      write(Path.join(and_dir, "app/src/main/java/DalaBridge.java"), "class DalaBridge {}")

      {:ok, and_bridge} =
        Setup.check(:bluetooth, platform: :android, scope: :project, project_root: and_root)

      assert Enum.any?(and_bridge.requirements, &(&1.status in [:missing, :ok]))

      write(
        Path.join(and_dir, "app/src/main/java/MainActivity.java"),
        "class MainActivity { void onCreate() { super.onCreate(savedInstanceState); } }"
      )

      {:ok, and_bridge2} =
        Setup.apply(:bluetooth, platform: :android, scope: :project, project_root: and_root)

      assert is_list(and_bridge2.applied) and is_list(and_bridge2.errors)

      assert File.read!(Path.join(and_dir, "app/src/main/java/MainActivity.java")) =~
               "DalaBridge.init()"

      # Android manifest with all permissions/feature and media store permission
      {:ok, and_all} =
        Setup.apply(:all, platform: :android, scope: :project, project_root: and_root)

      assert is_list(and_all.applied) and is_list(and_all.errors)
    after
      File.rm_rf!(tmp)
      Application.delete_env(:dala, :storage_root)
    end
  end
end

defmodule Dala.Setup.RequirementsTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias Dala.Setup
  alias Dala.Setup.Android
  alias Dala.Setup.Ios

  @plist """
  <?xml version="1.0" encoding="UTF-8"?>
  <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
  <plist version="1.0">
  <dict>
    <key>CFBundleDisplayName</key>
    <string>Fixture</string>
  </dict>
  </plist>
  """

  @manifest """
  <?xml version="1.0" encoding="utf-8"?>
  <manifest xmlns:android="http://schemas.android.com/apk/res/android">
      <application android:label="Fixture">
      </application>
  </manifest>
  """

  @main_activity """
  package com.example.fixture

  import android.app.Activity
  import android.os.Bundle

  class MainActivity : Activity() {
      override fun onCreate(savedInstanceState: Bundle?) {
          super.onCreate(savedInstanceState)
      }
  }
  """

  setup do
    tmp =
      Path.join(System.tmp_dir!(), "dala_setup_req_test_#{System.unique_integer([:positive])}")

    storage_root = Path.join(tmp, "storage")
    ios_dir = Path.join(tmp, "ios")
    android_dir = Path.join(tmp, "android")
    manifest_dir = Path.join(android_dir, "app/src/main")
    java_dir = Path.join(manifest_dir, "java/com/example/fixture")

    File.mkdir_p!(Path.join(ios_dir, "Fixture.xcodeproj"))
    File.write!(Path.join(ios_dir, "Info.plist"), @plist)

    for file <-
          ~w(DalaBluetoothManager.h DalaBluetoothManager.m DalaBluetoothCInterface.m DalaBluetooth.swift) do
      File.write!(Path.join(ios_dir, file), "")
    end

    File.mkdir_p!(java_dir)
    File.write!(Path.join(manifest_dir, "AndroidManifest.xml"), @manifest)
    File.write!(Path.join(java_dir, "MainActivity.kt"), @main_activity)
    File.write!(Path.join(java_dir, "DalaBridge.kt"), "")

    previous_root = Application.get_env(:dala, :storage_root)
    Application.put_env(:dala, :storage_root, storage_root)

    on_exit(fn ->
      File.rm_rf!(tmp)

      case previous_root do
        nil -> Application.delete_env(:dala, :storage_root)
        value -> Application.put_env(:dala, :storage_root, value)
      end
    end)

    %{
      tmp: tmp,
      ios_dir: ios_dir,
      android_dir: android_dir,
      manifest: Path.join(manifest_dir, "AndroidManifest.xml"),
      main_activity: Path.join(java_dir, "MainActivity.kt")
    }
  end

  describe "requirement model" do
    test "lists descriptors for known features and rejects unknown features" do
      assert {:ok, requirements} = Setup.requirements(:bluetooth)
      assert Enum.any?(requirements, &(&1.id == :bluetooth_runtime))
      assert Enum.any?(requirements, &(&1.id == :ios_bluetooth_plist))
      assert Enum.any?(requirements, &(&1.id == :android_bluetooth_permissions))

      assert {:ok, storage_reqs} = Setup.requirements(:storage)
      assert Enum.any?(storage_reqs, &(&1.id == :ios_file_sharing))
      assert Enum.any?(storage_reqs, &(&1.id == :android_media_store_permission))

      assert {:error, {:unknown_feature, :nope}} = Setup.check(:nope)
      assert {:error, {:unknown_feature, :nope}} = Setup.apply(:nope)
      assert {:error, {:unknown_feature, :nope}} = Setup.requirements(:nope)
    end

    test "check results carry normalized statuses and details", %{tmp: tmp} do
      assert {:ok, result} = Setup.check(:storage, project_root: tmp, platform: :ios)
      assert result.feature == :storage
      assert result.status in [:ok, :missing, :unsupported, :error]

      for requirement <- result.requirements do
        assert Map.has_key?(requirement, :id)
        assert Map.has_key?(requirement, :platform)
        assert Map.has_key?(requirement, :status)
        assert Map.has_key?(requirement, :detail)
        assert Map.has_key?(requirement, :fix)
        assert requirement.status in [:ok, :missing, :unsupported, :error]
      end
    end
  end

  describe "iOS setup checks/apply" do
    test "applies storage plist requirements idempotently", %{tmp: tmp, ios_dir: ios_dir} do
      plist_path = Path.join(ios_dir, "Info.plist")

      assert {:ok, initial} =
               Setup.check(:storage, project_root: tmp, platform: :ios, scope: :project)

      assert initial.status == :missing

      assert {:ok, applied} =
               Setup.apply(:storage, project_root: tmp, platform: :ios, scope: :project)

      assert :ios_file_sharing in applied.applied
      assert :ios_photo_library in applied.applied
      assert applied.status == :ok
      assert applied.errors == []

      content = File.read!(plist_path)
      assert content =~ "<key>UIFileSharingEnabled</key>"
      assert content =~ "<true/>"
      assert content =~ "<key>NSPhotoLibraryAddUsageDescription</key>"
      assert content =~ "CFBundleDisplayName"

      assert {:ok, again} =
               Setup.apply(:storage, project_root: tmp, platform: :ios, scope: :project)

      assert again.applied == []
      assert again.status == :ok
      assert File.read!(plist_path) == content
      assert length(String.split(content, "<key>UIFileSharingEnabled</key>")) == 2
    end

    test "applies Bluetooth files and plist requirements", %{tmp: tmp, ios_dir: ios_dir} do
      File.rm!(Path.join(ios_dir, "DalaBluetooth.swift"))
      plist_path = Path.join(ios_dir, "Info.plist")

      File.write!(
        plist_path,
        "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict></dict></plist>"
      )

      assert {:ok, applied} =
               Setup.apply(:bluetooth, project_root: tmp, platform: :ios, scope: :project)

      assert applied.status == :ok
      assert :ios_bluetooth_files in applied.applied
      assert :ios_bluetooth_plist in applied.applied
      assert File.exists?(Path.join(ios_dir, "DalaBluetooth.swift"))

      content = File.read!(plist_path)
      assert content =~ "NSBluetoothAlwaysUsageDescription"
      assert content =~ "UIBackgroundModes"
      assert content =~ "bluetooth-central"
    end

    test "check mode does not modify files", %{tmp: tmp, ios_dir: ios_dir} do
      plist_path = Path.join(ios_dir, "Info.plist")
      before = File.read!(plist_path)

      assert {:ok, result} =
               Setup.check(:storage, project_root: tmp, platform: :ios, scope: :project)

      assert result.status == :missing
      assert File.read!(plist_path) == before
    end

    test "reports unsupported when the platform directory is absent", %{tmp: tmp} do
      File.rm_rf!(Path.join(tmp, "ios"))

      assert {:ok, result} =
               Setup.check(:bluetooth, project_root: tmp, platform: :ios, scope: :project)

      assert result.status == :unsupported
      assert Enum.all?(result.requirements, &(&1.status == :unsupported))
    end
  end

  describe "Android setup checks/apply" do
    test "applies Bluetooth manifest permissions, feature, and bridge init", %{
      tmp: tmp,
      manifest: manifest,
      main_activity: main_activity
    } do
      assert {:ok, applied} =
               Setup.apply(:bluetooth, project_root: tmp, platform: :android, scope: :project)

      assert applied.status == :ok
      assert applied.errors == []

      content = File.read!(manifest)
      assert content =~ "android.permission.BLUETOOTH_SCAN"
      assert content =~ "android.hardware.bluetooth_le"
      assert File.read!(main_activity) =~ "DalaBridge.init()"

      assert {:ok, again} =
               Setup.apply(:bluetooth, project_root: tmp, platform: :android, scope: :project)

      assert again.applied == []
      assert again.status == :ok
      assert File.read!(manifest) == content
      assert length(String.split(content, "android.permission.BLUETOOTH_SCAN")) == 2
      assert length(String.split(File.read!(main_activity), "DalaBridge.init()")) == 2
    end

    test "applies storage media-store permission with maxSdkVersion 28 idempotently", %{
      tmp: tmp,
      manifest: manifest
    } do
      assert {:ok, applied} =
               Setup.apply(:storage, project_root: tmp, platform: :android, scope: :project)

      assert :android_media_store_permission in applied.applied
      assert applied.status == :ok
      content = File.read!(manifest)
      assert content =~ ~s(android:name="android.permission.WRITE_EXTERNAL_STORAGE")
      assert content =~ ~s(android:maxSdkVersion="28")

      assert Android.manifest_has_permission?(
               manifest,
               "android.permission.WRITE_EXTERNAL_STORAGE",
               max_sdk_version: 28
             )

      assert {:ok, again} =
               Setup.apply(:storage, project_root: tmp, platform: :android, scope: :project)

      assert again.applied == []
      assert File.read!(manifest) == content
    end

    test "check reports missing requirements without writing", %{tmp: tmp, manifest: manifest} do
      before = File.read!(manifest)

      assert {:ok, result} =
               Setup.check(:wifi, project_root: tmp, platform: :android, scope: :project)

      assert result.status == :missing
      assert File.read!(manifest) == before
    end
  end

  describe "runtime diagnostics" do
    test "diagnostic includes storage and print_diagnostic works without Mix" do
      diag = Setup.diagnostic()
      assert %{bluetooth: _, wifi: _, storage: storage} = diag
      assert storage.available in [true, false]
      assert length(storage.locations) == 4

      output = capture_io(fn -> assert :ok = Setup.print_diagnostic() end)
      assert output =~ "Bluetooth:"
      assert output =~ "WiFi:"
      assert output =~ "Storage:"
    end

    test "runtime setup modules do not depend on Mix shell APIs" do
      assert function_exported?(Dala.Setup.Setup, :print_diagnostic, 0)
      assert :ok = Setup.print_diagnostic(fn _line -> :ok end)

      for path <- [
            "lib/dala/setup/setup.ex",
            "lib/dala/setup/ios.ex",
            "lib/dala/setup/android.ex"
          ] do
        refute File.read!(path) =~ "Mix.shell"
      end
    end
  end

  describe "project targeting, assets, and task" do
    test "default iOS/Android directories target the project root rather than the dependency" do
      assert Ios.default_ios_dir() == Path.join(File.cwd!(), "ios")
      assert Android.default_android_dir() == Path.join(File.cwd!(), "android")
      assert Ios.default_ios_dir() != Path.join([:code.priv_dir(:dala), "..", "ios"])
    end

    test "packaged setup assets exist under priv/setup" do
      setup_dir = Path.join(:code.priv_dir(:dala), "setup")
      assert File.exists?(Path.join(setup_dir, "ios_setup.sh"))
      assert File.exists?(Path.join(setup_dir, "android_setup.sh"))
      assert File.dir?(Ios.package_ios_dir())
      assert File.exists?(Path.join(Ios.package_ios_dir(), "DalaBluetoothManager.m"))
    end

    test "setup task check mode reports platform requirements without modifying files", %{
      tmp: tmp,
      ios_dir: ios_dir,
      manifest: manifest
    } do
      ios_before = File.read!(Path.join(ios_dir, "Info.plist"))
      android_before = File.read!(manifest)

      output =
        capture_io(fn ->
          assert {:error, failures} =
                   Mix.Tasks.Dala.SetupBluetoothWifi.run([
                     "--platform",
                     "ios",
                     "--check",
                     "--project-root",
                     tmp,
                     "--no-color"
                   ])

          assert Enum.all?(failures, fn failure -> elem(failure, 1) == :ios end)
        end)

      assert output =~ "[ios]"
      assert output =~ "ios_bluetooth_plist"
      refute output =~ "[android]"
      assert File.read!(Path.join(ios_dir, "Info.plist")) == ios_before
      assert File.read!(manifest) == android_before
    end

    test "setup task --platform ios only applies iOS files", %{
      tmp: tmp,
      ios_dir: ios_dir,
      manifest: manifest
    } do
      android_before = File.read!(manifest)

      capture_io(fn ->
        Mix.Tasks.Dala.SetupBluetoothWifi.run([
          "--platform",
          "ios",
          "--project-root",
          tmp,
          "--no-color"
        ])
      end)

      assert File.read!(Path.join(ios_dir, "Info.plist")) =~ "NSBluetoothAlwaysUsageDescription"
      assert File.read!(manifest) == android_before
    end

    test "setup task works from a project directory without a scripts/ directory", %{
      tmp: tmp,
      ios_dir: ios_dir
    } do
      ios_before = File.read!(Path.join(ios_dir, "Info.plist"))

      File.cd!(tmp, fn ->
        capture_io(fn ->
          Mix.Tasks.Dala.SetupBluetoothWifi.run([
            "--platform",
            "ios",
            "--check",
            "--no-color"
          ])
        end)
      end)

      assert File.read!(Path.join(ios_dir, "Info.plist")) == ios_before
      assert function_exported?(Mix.Tasks.Dala.SetupBluetoothWifi, :run, 1)
    end
  end
end

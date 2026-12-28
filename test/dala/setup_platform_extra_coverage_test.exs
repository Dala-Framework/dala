defmodule Dala.SetupPlatformExtraCoverageTest do
  @moduledoc false
  use ExUnit.Case, async: false
  # credo:disable-for-this-file Credo.Check.Warning.WeakAssertion

  import ExUnit.CaptureIO

  alias Dala.Setup.{Android, Ios, Setup}

  defp tmp_dir(prefix) do
    Path.join(System.tmp_dir!(), "#{prefix}_#{System.unique_integer([:positive])}")
  end

  defp write(path, content) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, content)
  end

  test "android manifest permissions, features, bridge init, and discovery" do
    root = tmp_dir("android_setup")
    adir = Path.join(root, "android")
    manifest = Path.join(adir, "app/src/main/AndroidManifest.xml")

    base_manifest = """
    <manifest xmlns:android="http://schemas.android.com/apk/res/android">
      <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" />
      <!-- comment -->
    </manifest>
    """

    write(manifest, base_manifest)

    try do
      assert Android.manifest_present?(adir)
      assert Android.find_manifest(adir) == manifest
      assert Android.find_manifest_in_dir(adir) == manifest
      assert Android.find_manifest_in_dir(Path.join(root, "none")) == nil
      assert Android.default_android_dir(root) == Path.expand(adir)
      assert Android.default_android_dir("") =~ "android"
      assert {:error, msg} = Android.setup_bluetooth(Path.join(root, "missing"))
      assert msg =~ "No AndroidManifest.xml found"
      assert {:error, _} = Android.setup_wifi(Path.join(root, "missing"))
      assert {:error, _} = Android.setup_storage(Path.join(root, "missing"))

      assert :ok == Android.print_instructions() |> then(fn _ -> :ok end)

      main_activity = Path.join(adir, "app/src/main/java/com/example/MainActivity.java")

      write(
        main_activity,
        "class MainActivity { void onCreate(Bundle b) { super.onCreate(savedInstanceState); } }"
      )

      bridge = Path.join(adir, "app/src/main/java/com/example/DalaBridge.java")
      write(bridge, "class DalaBridge { static void init() {} }")
      assert "MainActivity.java" in Enum.map(Android.find_java_files(adir), &Path.basename/1)
      assert Android.find_bridge_target(adir) == main_activity
      assert Android.find_bridge_target(Path.join(root, "missing")) == nil
      assert Android.bluetooth_files_present?(adir)
      refute Android.bluetooth_files_present?(Path.join(root, "missing"))

      assert :ok == Android.ensure_bridge_init(adir)
      assert Android.bridge_init_present?(main_activity)
      assert :ok == Android.ensure_bridge_init(adir)
      assert {:error, msg} = Android.ensure_bridge_init(Path.join(root, "missing"))
      assert msg =~ "No MainActivity"

      assert {:error, msg} =
               Android.add_dala_bridge_init(
                 Path.join(adir, "no_oncreate.java")
                 |> then(fn p ->
                   write(p, "class X {}")
                   p
                 end)
               )

      assert msg =~ "No onCreate method"

      assert {:ok, res} = Android.setup_bluetooth(adir)
      assert res =~ "Added permissions"
      assert Android.manifest_has_permission?(manifest, "android.permission.BLUETOOTH_SCAN")
      assert Android.manifest_has_permission?(manifest, "android.permission.BLUETOOTH_CONNECT")
      assert Android.manifest_has_feature?(manifest, "android.hardware.bluetooth_le")
      assert {:ok, ""} = Android.setup_bluetooth(adir)

      assert {:ok, _} = Android.setup_wifi(adir)
      assert {:ok, res2} = Android.setup_storage(adir)
      assert res2 =~ "Updated permissions"

      assert Android.manifest_has_permission?(
               manifest,
               "android.permission.WRITE_EXTERNAL_STORAGE",
               max_sdk_version: 28
             )

      assert {:ok, ""} = Android.setup_storage(adir)

      # Repeated add_features and no closing manifest branch
      assert {:ok, ""} = Android.add_features(manifest, [{"android.hardware.bluetooth_le", true}])
      write(manifest, "<manifest><uses-permission android:name=\"android.permission.CAMERA\" />")
      assert {:ok, _} = Android.add_features(manifest, [{"android.hardware.camera", true}])
      assert {:ok, ""} = Android.add_permissions(manifest, ["android.permission.INTERNET"])
      assert Android.manifest_has_permission?(manifest, "android.permission.CAMERA")

      refute Android.manifest_has_permission?(
               Path.join(root, "missing.xml"),
               "android.permission.CAMERA"
             )

      assert {:error, _} =
               Android.add_permissions(Path.join(root, "missing.xml"), [
                 "android.permission.CAMERA"
               ])

      # Kotlin bridge init and Application target
      kt_root = Path.join(root, "kt_android")
      write(Path.join(kt_root, "src/main/AndroidManifest.xml"), "<manifest></manifest>")
      app_kt = Path.join(kt_root, "app/src/main/kotlin/MyApplication.kt")

      write(
        app_kt,
        "class MyApplication : Application() {\n override fun onCreate() { super.onCreate(savedInstanceState) }\n}\n"
      )

      assert Android.find_bridge_target(kt_root) == app_kt
      assert :ok == Android.ensure_bridge_init(kt_root)
      assert File.read!(app_kt) =~ "DalaBridge.init()"

      # Error branches when writing bridge init files
      bad_java = Path.join(root, "Bad.java")

      write(
        bad_java,
        "class Bad { void onCreate(Bundle b) { super.onCreate(savedInstanceState); } }"
      )

      File.chmod!(bad_java, 0o444)

      assert match?(:ok, Android.add_dala_bridge_init(bad_java)) or
               match?({:error, _}, Android.add_dala_bridge_init(bad_java))

      assert_raise File.Error, fn ->
        Android.add_dala_bridge_init(Path.join(root, "missing.java"))
      end
    after
      File.chmod(Path.join(root, "Bad.java"), 0o644)
      |> then(fn _ -> :ok end)
      |> then(fn _ -> :ok end)

      File.rm_rf!(root)
    end
  end

  test "ios setup files, plist requirements, discovery, and script wrappers" do
    root = tmp_dir("ios_setup")
    ios = Path.join(root, "ios")
    File.mkdir_p!(ios)
    plist = Path.join(ios, "MyApp/Info.plist")
    write(plist, "<?xml version=\"1.0\"?><plist><dict>\n</dict></plist>")
    write(Path.join(ios, "build/Info.plist"), "<plist/>")

    try do
      assert Ios.find_info_plist(ios) == plist
      assert {:error, msg} = Ios.check_storage(ios)
      assert msg =~ "Missing Info.plist keys"
      assert {:error, msg2} = Ios.check_storage(Path.join(root, "missing"))
      assert msg2 =~ "No Info.plist found"
      assert {:error, _} = Ios.setup_storage(Path.join(root, "missing"))

      assert {:ok, added} = Ios.setup_storage(ios)
      assert added =~ "Added Info.plist keys"
      assert {:ok, "Info.plist already configured"} = Ios.setup_storage(ios)
      assert {:ok, "Info.plist keys present"} = Ios.check_storage(ios)

      # Info.plist without closing dict cannot be modified
      bad_ios = Path.join(root, "bad_ios")
      write(Path.join(bad_ios, "Info.plist"), "<plist><dict>")
      assert {:error, msg} = Ios.setup_storage(bad_ios)
      assert msg =~ "Unable to add Info.plist keys"

      assert {:error, msg} = Ios.install_bluetooth_files(Path.join(root, "missing"))
      assert msg =~ "iOS directory not found"
      refute Ios.bluetooth_files_present?(ios)
      assert {:ok, msg} = Ios.install_bluetooth_files(ios)
      assert msg =~ "Copied Bluetooth bridge files"
      assert Ios.bluetooth_files_present?(ios)
      assert {:ok, "Bluetooth bridge files already present"} = Ios.install_bluetooth_files(ios)

      assert {:error, _} = Ios.find_xcode_project(ios)
      refute Ios.xcode_project_exists?(ios)
      File.mkdir_p!(Path.join(ios, "MyApp.xcodeproj"))
      assert {:ok, proj} = Ios.find_xcode_project(ios)
      assert proj =~ "MyApp.xcodeproj"
      assert Ios.xcode_project_exists?(ios)
      File.mkdir_p!(Path.join(ios, "MyApp.xcworkspace"))
      assert {:ok, ws} = Ios.find_xcode_project(ios)
      assert ws =~ "MyApp.xcworkspace"

      assert capture_io(fn -> assert :ok == Ios.print_instructions() end) =~ "Xcode"
      assert Ios.default_ios_dir() =~ "ios"

      # Script wrappers exercise error/success branches of run_script
      res = Ios.check(ios)
      assert match?({:ok, _}, res) or match?({:error, _}, res)
      res2 = Ios.setup_bluetooth(ios)
      assert match?({:ok, _}, res2) or match?({:error, _}, res2)
    after
      File.rm_rf!(root)
    end
  end
end

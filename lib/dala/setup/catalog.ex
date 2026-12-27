defmodule Dala.Setup.Catalog do
  @moduledoc false

  alias Dala.Setup.Android
  alias Dala.Setup.Ios
  alias Dala.Setup.Requirement

  @features [:bluetooth, :wifi, :storage]

  @ios_bluetooth_plist [
    {"NSBluetoothAlwaysUsageDescription", "This app uses Bluetooth to connect to nearby devices.",
     :string},
    {"NSBluetoothPeripheralUsageDescription",
     "This app uses Bluetooth to connect to nearby devices.", :string},
    {"NSLocalNetworkUsageDescription", "This app uses the local network for device discovery.",
     :string},
    {"NSBonjourServices", ["_dala._tcp"], :array},
    {"UIBackgroundModes", ["bluetooth-central"], :array}
  ]

  @ios_wifi_plist [
    {"NSLocalNetworkUsageDescription", "This app uses the local network for device discovery.",
     :string},
    {"NSBonjourServices", ["_dala._tcp"], :array}
  ]

  @ios_storage_plist [
    {"UIFileSharingEnabled", true, :boolean},
    {"NSPhotoLibraryAddUsageDescription",
     "This app needs access to the photo library to save photos and videos.", :string}
  ]

  @bluetooth_permissions [
    "android.permission.BLUETOOTH",
    "android.permission.BLUETOOTH_ADMIN",
    "android.permission.BLUETOOTH_SCAN",
    "android.permission.BLUETOOTH_CONNECT",
    "android.permission.ACCESS_FINE_LOCATION"
  ]

  @wifi_permissions [
    "android.permission.ACCESS_WIFI_STATE",
    "android.permission.CHANGE_WIFI_STATE"
  ]

  @media_store_permission [
    {"android.permission.WRITE_EXTERNAL_STORAGE", [max_sdk_version: 28]}
  ]

  @spec features() :: [atom()]
  def features, do: @features

  @spec requirements(atom()) ::
          [Requirement.t()] | {:error, {:unknown_feature, atom()}}
  def requirements(:all), do: Enum.flat_map(@features, &requirements/1)

  def requirements(:bluetooth), do: bluetooth_requirements()
  def requirements(:wifi), do: wifi_requirements()
  def requirements(:storage), do: storage_requirements()
  def requirements(other), do: {:error, {:unknown_feature, other}}

  defp bluetooth_requirements do
    [
      req(
        :bluetooth_runtime,
        :bluetooth,
        :runtime,
        :runtime,
        "Bluetooth runtime availability",
        "Ensure Bluetooth is supported and permissions are granted",
        &check_bluetooth_runtime/1
      ),
      req(
        :ios_xcode_project,
        :bluetooth,
        :ios,
        :project,
        "iOS Xcode project",
        "Create an Xcode project in ios/",
        &check_ios_xcode_project/1
      ),
      req(
        :ios_bluetooth_files,
        :bluetooth,
        :ios,
        :project,
        "iOS Bluetooth bridge source files",
        "Run mix dala.setup_bluetooth_wifi --platform ios",
        &check_ios_bluetooth_files/1,
        &apply_ios_bluetooth_files/1
      ),
      req(
        :ios_bluetooth_plist,
        :bluetooth,
        :ios,
        :project,
        "iOS Bluetooth Info.plist usage descriptions",
        "Add Bluetooth usage descriptions and background modes to Info.plist",
        &check_ios_bluetooth_plist/1,
        &apply_ios_bluetooth_plist/1
      ),
      req(
        :android_manifest,
        :bluetooth,
        :android,
        :project,
        "AndroidManifest.xml",
        "Create or restore android/.../AndroidManifest.xml",
        &check_android_manifest/1
      ),
      req(
        :android_bluetooth_permissions,
        :bluetooth,
        :android,
        :project,
        "Android Bluetooth permissions",
        "Run mix dala.setup_bluetooth_wifi --platform android",
        &check_android_bluetooth_permissions/1,
        &apply_android_bluetooth_permissions/1
      ),
      req(
        :android_bluetooth_feature,
        :bluetooth,
        :android,
        :project,
        "Android BLE feature declaration",
        "Declare android.hardware.bluetooth_le with required=false",
        &check_android_bluetooth_feature/1,
        &apply_android_bluetooth_feature/1
      ),
      req(
        :android_bridge_file,
        :bluetooth,
        :android,
        :project,
        "Android DalaBridge file",
        "Ensure DalaBridge.java or DalaBridge.kt exists in the Android project",
        &check_android_bridge_file/1
      ),
      req(
        :android_bridge_init,
        :bluetooth,
        :android,
        :project,
        "Android DalaBridge.init() call",
        "Call DalaBridge.init() from MainActivity/Application onCreate",
        &check_android_bridge_init/1,
        &apply_android_bridge_init/1
      )
    ]
  end

  defp wifi_requirements do
    [
      req(
        :wifi_runtime,
        :wifi,
        :runtime,
        :runtime,
        "WiFi runtime availability",
        "Ensure WiFi is supported and permissions are granted",
        &check_wifi_runtime/1
      ),
      req(
        :ios_wifi_plist,
        :wifi,
        :ios,
        :project,
        "iOS local network Info.plist keys",
        "Add local network usage description and Bonjour services to Info.plist",
        &check_ios_wifi_plist/1,
        &apply_ios_wifi_plist/1
      ),
      req(
        :android_wifi_permissions,
        :wifi,
        :android,
        :project,
        "Android WiFi permissions",
        "Run mix dala.setup_bluetooth_wifi --platform android",
        &check_android_wifi_permissions/1,
        &apply_android_wifi_permissions/1
      )
    ]
  end

  defp storage_requirements do
    [
      req(
        :storage_runtime,
        :storage,
        :runtime,
        :runtime,
        "Storage runtime locations",
        "Ensure app storage locations resolve and are writable",
        &check_storage_runtime/1
      ),
      req(
        :ios_file_sharing,
        :storage,
        :ios,
        :project,
        "iOS Documents file sharing",
        "Set UIFileSharingEnabled to true in Info.plist so Documents is visible in Files",
        &check_ios_file_sharing/1,
        &apply_ios_file_sharing/1
      ),
      req(
        :ios_photo_library,
        :storage,
        :ios,
        :project,
        "iOS photo library usage description",
        "Add NSPhotoLibraryAddUsageDescription to Info.plist",
        &check_ios_photo_library/1,
        &apply_ios_photo_library/1
      ),
      req(
        :android_media_store_permission,
        :storage,
        :android,
        :project,
        "Android legacy media store permission",
        "Add WRITE_EXTERNAL_STORAGE with maxSdkVersion=28 for API 28 and below",
        &check_android_media_store_permission/1,
        &apply_android_media_store_permission/1
      )
    ]
  end

  defp req(id, feature, platform, scope, description, fix, check, apply \\ nil) do
    Requirement.new(id, feature, platform, scope, description, fix, check, apply)
  end

  # ── Runtime checks ─────────────────────────────────────────────────────────

  defp check_bluetooth_runtime(_context) do
    case Dala.Setup.Setup.check_bluetooth() do
      {:ok, state} ->
        {:ok, "state: #{inspect(state)}"}

      {:error, :bluetooth_nif_not_available} ->
        {:unsupported, "Bluetooth NIF not available"}

      {:error, :bluetooth_not_supported} ->
        {:unsupported, "Bluetooth not supported"}

      {:error, :bluetooth_permission_denied} ->
        {:missing, "Bluetooth permission denied",
         "Request Bluetooth permission with Dala.Permissions.request(socket, :bluetooth)"}
    end
  end

  defp check_wifi_runtime(_context) do
    case Dala.Setup.Setup.check_wifi() do
      {:ok, %{connected: true}} -> {:ok, "connected"}
      {:ok, %{connected: false}} -> {:ok, "available but not connected"}
      {:error, :wifi_nif_not_available} -> {:unsupported, "WiFi NIF not available"}
      {:error, :wifi_not_available} -> {:unsupported, "WiFi not available"}
    end
  end

  defp check_storage_runtime(_context) do
    locations = [:temp, :documents, :cache, :app_support]

    failures =
      Enum.reduce(locations, [], fn location, acc ->
        case probe_storage_location(location) do
          :ok -> acc
          {:error, reason} -> [{location, reason} | acc]
        end
      end)

    if failures == [] do
      {:ok, "all core locations resolve and are writable"}
    else
      details =
        failures
        |> Enum.reverse()
        |> Enum.map_join(", ", fn {location, reason} -> "#{location}: #{inspect(reason)}" end)

      {:error, "storage locations unavailable: #{details}"}
    end
  end

  defp probe_storage_location(location) do
    probe = {location, ".dala_setup_probe_#{System.unique_integer([:positive])}"}

    with {:ok, _path} <- Dala.Storage.resolve_dir(location),
         {:ok, path} <- Dala.Storage.write(probe, "ok"),
         :ok <- Dala.Storage.delete(probe) do
      _ = path
      :ok
    else
      {:error, reason} -> {:error, reason}
      other -> {:error, other}
    end
  rescue
    error -> {:error, Exception.message(error)}
  end

  # ── iOS checks/apply ───────────────────────────────────────────────────────

  defp check_ios_xcode_project(context) do
    case ios_directory(context) do
      {:unsupported, _} = unsupported ->
        unsupported

      {:ok, dir} ->
        if Ios.xcode_project_exists?(dir) do
          {:ok, "Xcode project found"}
        else
          {:missing, "No Xcode project or workspace found in #{dir}",
           "Create an Xcode project in ios/"}
        end
    end
  end

  defp check_ios_bluetooth_files(context) do
    case ios_directory(context) do
      {:unsupported, _} = unsupported ->
        unsupported

      {:ok, dir} ->
        if Ios.bluetooth_files_present?(dir) do
          {:ok, "Bluetooth bridge files present"}
        else
          {:missing, "Missing iOS Bluetooth bridge files in #{dir}",
           "Run mix dala.setup_bluetooth_wifi --platform ios"}
        end
    end
  end

  defp apply_ios_bluetooth_files(context) do
    case ios_directory(context) do
      {:ok, dir} -> Ios.install_bluetooth_files(dir)
      {:unsupported, reason} -> {:error, reason}
    end
  end

  defp check_ios_bluetooth_plist(context), do: check_ios_plist(context, @ios_bluetooth_plist)
  defp apply_ios_bluetooth_plist(context), do: apply_ios_plist(context, @ios_bluetooth_plist)
  defp check_ios_wifi_plist(context), do: check_ios_plist(context, @ios_wifi_plist)
  defp apply_ios_wifi_plist(context), do: apply_ios_plist(context, @ios_wifi_plist)

  defp check_ios_file_sharing(context) do
    check_ios_plist(context, [
      Enum.find(@ios_storage_plist, &(elem(&1, 0) == "UIFileSharingEnabled"))
    ])
  end

  defp apply_ios_file_sharing(context) do
    apply_ios_plist(context, [
      Enum.find(@ios_storage_plist, &(elem(&1, 0) == "UIFileSharingEnabled"))
    ])
  end

  defp check_ios_photo_library(context) do
    check_ios_plist(
      context,
      [Enum.find(@ios_storage_plist, &(elem(&1, 0) == "NSPhotoLibraryAddUsageDescription"))]
    )
  end

  defp apply_ios_photo_library(context) do
    apply_ios_plist(
      context,
      [Enum.find(@ios_storage_plist, &(elem(&1, 0) == "NSPhotoLibraryAddUsageDescription"))]
    )
  end

  defp check_ios_plist(context, requirements) do
    case ios_directory(context) do
      {:unsupported, _} = unsupported -> unsupported
      {:ok, dir} -> Ios.check_plist_requirements(dir, requirements)
    end
  end

  defp apply_ios_plist(context, requirements) do
    case ios_directory(context) do
      {:ok, dir} -> Ios.apply_plist_requirements(dir, requirements)
      {:unsupported, reason} -> {:error, reason}
    end
  end

  defp ios_directory(context) do
    dir = Path.join(project_root(context), "ios")
    if File.dir?(dir), do: {:ok, dir}, else: {:unsupported, "No ios/ directory in project"}
  end

  # ── Android checks/apply ───────────────────────────────────────────────────

  defp check_android_manifest(context) do
    with {:ok, _path} <- android_manifest(context) do
      {:ok, "AndroidManifest.xml found"}
    end
    |> normalize_manifest_result()
  end

  defp check_android_bluetooth_permissions(context) do
    check_android_permissions(context, @bluetooth_permissions)
  end

  defp apply_android_bluetooth_permissions(context) do
    apply_android_permissions(context, @bluetooth_permissions)
  end

  defp check_android_wifi_permissions(context) do
    check_android_permissions(context, @wifi_permissions)
  end

  defp apply_android_wifi_permissions(context) do
    apply_android_permissions(context, @wifi_permissions)
  end

  defp check_android_permissions(context, permissions) do
    case android_manifest(context) do
      {:ok, path} ->
        missing = Enum.reject(permissions, &Android.manifest_has_permission?(path, &1))

        if missing == [] do
          {:ok, "permissions present"}
        else
          {:missing, "Missing permissions: #{Enum.join(missing, ", ")}",
           "Run mix dala.setup_bluetooth_wifi --platform android"}
        end

      {:error, {:unsupported, reason}} ->
        {:unsupported, reason}

      {:error, {:missing, reason}} ->
        {:missing, reason, "Create or restore AndroidManifest.xml"}
    end
  end

  defp apply_android_permissions(context, permissions) do
    case android_manifest(context) do
      {:ok, path} -> Android.add_permissions(path, permissions)
      {:error, {_kind, reason}} -> {:error, reason}
    end
  end

  defp check_android_bluetooth_feature(context) do
    case android_manifest(context) do
      {:ok, path} ->
        if Android.manifest_has_feature?(path, "android.hardware.bluetooth_le") do
          {:ok, "BLE feature declared"}
        else
          {:missing, "Missing android.hardware.bluetooth_le uses-feature entry",
           "Run mix dala.setup_bluetooth_wifi --platform android"}
        end

      {:error, {:unsupported, reason}} ->
        {:unsupported, reason}

      {:error, {:missing, reason}} ->
        {:missing, reason, "Create or restore AndroidManifest.xml"}
    end
  end

  defp apply_android_bluetooth_feature(context) do
    case android_manifest(context) do
      {:ok, path} -> Android.add_features(path, [{"android.hardware.bluetooth_le", "false"}])
      {:error, {_kind, reason}} -> {:error, reason}
    end
  end

  defp check_android_bridge_file(context) do
    case android_directory(context) do
      {:unsupported, _} = unsupported ->
        unsupported

      {:ok, dir} ->
        if Android.bluetooth_files_present?(dir) do
          {:ok, "DalaBridge source file present"}
        else
          {:missing, "Missing DalaBridge.java or DalaBridge.kt in #{dir}",
           "Ensure the Android project includes DalaBridge.java or DalaBridge.kt"}
        end
    end
  end

  defp check_android_bridge_init(context) do
    case android_directory(context) do
      {:unsupported, _} = unsupported ->
        unsupported

      {:ok, dir} ->
        case Android.find_bridge_target(dir) do
          nil ->
            {:missing, "No MainActivity or Application class found in #{dir}",
             "Create MainActivity or Application class with an onCreate method"}

          path ->
            if Android.bridge_init_present?(path) do
              {:ok, "DalaBridge.init() present in #{Path.basename(path)}"}
            else
              {:missing, "DalaBridge.init() missing from #{Path.basename(path)}",
               "Run mix dala.setup_bluetooth_wifi --platform android"}
            end
        end
    end
  end

  defp apply_android_bridge_init(context) do
    case android_directory(context) do
      {:ok, dir} -> Android.ensure_bridge_init(dir)
      {:unsupported, reason} -> {:error, reason}
    end
  end

  defp check_android_media_store_permission(context) do
    case android_manifest(context) do
      {:ok, path} ->
        if Android.manifest_has_permission?(path, "android.permission.WRITE_EXTERNAL_STORAGE",
             max_sdk_version: 28
           ) do
          {:ok, "legacy media store permission present"}
        else
          {:missing, "Missing WRITE_EXTERNAL_STORAGE permission with maxSdkVersion=\"28\"",
           "Run mix dala.setup_bluetooth_wifi or apply the :storage setup feature"}
        end

      {:error, {:unsupported, reason}} ->
        {:unsupported, reason}

      {:error, {:missing, reason}} ->
        {:missing, reason, "Create or restore AndroidManifest.xml"}
    end
  end

  defp apply_android_media_store_permission(context) do
    case android_manifest(context) do
      {:ok, path} -> Android.add_permissions(path, @media_store_permission)
      {:error, {_kind, reason}} -> {:error, reason}
    end
  end

  defp android_directory(context) do
    dir = Path.join(project_root(context), "android")

    if File.dir?(dir), do: {:ok, dir}, else: {:unsupported, "No android/ directory in project"}
  end

  defp android_manifest(context) do
    case android_directory(context) do
      {:unsupported, reason} ->
        {:error, {:unsupported, reason}}

      {:ok, dir} ->
        case Android.find_manifest(dir) do
          nil -> {:error, {:missing, "No AndroidManifest.xml found in #{dir}"}}
          path -> {:ok, path}
        end
    end
  end

  defp normalize_manifest_result({:ok, detail}), do: {:ok, detail}
  defp normalize_manifest_result({:error, {:unsupported, reason}}), do: {:unsupported, reason}

  defp normalize_manifest_result({:error, {:missing, reason}}),
    do: {:missing, reason, "Create or restore AndroidManifest.xml"}

  defp project_root(context) do
    case context[:project_root] do
      root when is_binary(root) and root != "" ->
        Path.expand(root)

      _ ->
        case Application.get_env(:dala, :project_root) do
          root when is_binary(root) and root != "" -> Path.expand(root)
          _ -> File.cwd!()
        end
    end
  end
end

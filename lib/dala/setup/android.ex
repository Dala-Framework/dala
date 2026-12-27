defmodule Dala.Setup.Android do
  @moduledoc """
  Android Bluetooth/WiFi/storage setup automation for Dala.

  This module provides automated setup for Android project requirements by
  configuring AndroidManifest.xml with required permissions/features and
  ensuring `DalaBridge.init()` is called in the MainActivity or Application.

  ## Usage

  From the command line (via Mix task):

      mix dala.setup_bluetooth_wifi --platform android

  From Elixir code:

      Dala.Setup.Android.setup_bluetooth()
      Dala.Setup.Android.setup_bluetooth("/path/to/android/directory")
      Dala.Setup.Android.setup_storage()

  Project-relative defaults target `File.cwd!()/android` (or
  `Application.get_env(:dala, :project_root)`).

  ## What it does

  1. Finds AndroidManifest.xml in the android/ directory
  2. Adds required Bluetooth permissions:
     - BLUETOOTH
     - BLUETOOTH_ADMIN
     - BLUETOOTH_SCAN
     - BLUETOOTH_CONNECT
     - ACCESS_FINE_LOCATION
  3. Adds required WiFi permissions:
     - ACCESS_WIFI_STATE
     - CHANGE_WIFI_STATE
  4. Adds uses-feature for bluetooth_le with required=false
  5. Ensures DalaBridge.init() is called in MainActivity/Application

  ### Storage requirements

  `setup_storage/1` adds `WRITE_EXTERNAL_STORAGE` with `maxSdkVersion="28"`
  for legacy MediaStore access. On API 29+ app-created media needs no
  permission.

  ## Prerequisites

  - Android project must exist with an AndroidManifest.xml
  - DalaBridge.java or DalaBridge.kt should be present in the project
  """

  @type result :: {:ok, String.t()} | {:error, String.t()}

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

  @storage_permissions [
    {"android.permission.WRITE_EXTERNAL_STORAGE", [max_sdk_version: 28]}
  ]

  @bluetooth_features [
    {"android.hardware.bluetooth_le", "false"}
  ]

  # ── Public API ───────────────────────────────────────────────────────────────

  @doc """
  Run the Android Bluetooth setup.

  Adds Bluetooth permissions and features to AndroidManifest.xml.
  Idempotent — will not duplicate entries.

  Returns `{:ok, message}` on success, `{:error, reason}` on failure.
  """
  @spec setup_bluetooth(String.t() | nil) :: result()
  def setup_bluetooth(android_dir \\ nil) do
    android_dir = android_dir || default_android_dir()

    with {:ok, manifest_path} <- require_manifest(android_dir),
         {:ok, permissions} <- add_permissions(manifest_path, @bluetooth_permissions),
         {:ok, features} <- add_features(manifest_path, @bluetooth_features) do
      {:ok, join_messages([permissions, features])}
    end
  end

  @doc """
  Run the Android WiFi setup.

  Adds WiFi permissions to AndroidManifest.xml.
  Idempotent — will not duplicate entries.

  Returns `{:ok, message}` on success, `{:error, reason}` on failure.
  """
  @spec setup_wifi(String.t() | nil) :: result()
  def setup_wifi(android_dir \\ nil) do
    android_dir = android_dir || default_android_dir()

    with {:ok, manifest_path} <- require_manifest(android_dir) do
      add_permissions(manifest_path, @wifi_permissions)
    end
  end

  @doc """
  Run the Android storage setup.

  Adds the legacy `WRITE_EXTERNAL_STORAGE` permission with
  `maxSdkVersion="28"` for MediaStore access on API 28 and below. Idempotent.
  """
  @spec setup_storage(String.t() | nil) :: result()
  def setup_storage(android_dir \\ nil) do
    android_dir = android_dir || default_android_dir()

    with {:ok, manifest_path} <- require_manifest(android_dir) do
      add_permissions(manifest_path, @storage_permissions)
    end
  end

  @doc """
  Check if DalaBridge.init() is called in the project.

  Looks for the init call in MainActivity or Application class files and adds
  it automatically if the file is found.
  """
  @spec ensure_bridge_init(String.t() | nil) :: :ok | {:error, String.t()}
  def ensure_bridge_init(android_dir \\ nil) do
    android_dir = android_dir || default_android_dir()

    case find_bridge_target(android_dir) do
      nil ->
        {:error, "No MainActivity or Application class found"}

      target_file ->
        if bridge_init_present?(target_file) do
          :ok
        else
          add_dala_bridge_init(target_file)
        end
    end
  end

  @doc """
  Check if DalaBridge.java or DalaBridge.kt exists in the project.
  """
  @spec bluetooth_files_present?(String.t() | nil) :: boolean()
  def bluetooth_files_present?(android_dir \\ nil) do
    android_dir = android_dir || default_android_dir()

    find_java_files(android_dir)
    |> Enum.any?(fn path ->
      Path.basename(path) in ["DalaBridge.java", "DalaBridge.kt"]
    end)
  end

  @doc """
  Check if AndroidManifest.xml exists in the project.
  """
  @spec manifest_present?(String.t() | nil) :: boolean()
  def manifest_present?(android_dir \\ nil) do
    android_dir = android_dir || default_android_dir()
    find_manifest(android_dir) != nil
  end

  @doc """
  Find the AndroidManifest.xml path.

  Searches both common Android project layouts:
  - `android/src/main/AndroidManifest.xml`
  - `android/app/src/main/AndroidManifest.xml`

  Returns the path if found, nil otherwise.
  """
  @spec find_manifest(String.t() | nil) :: String.t() | nil
  def find_manifest(android_dir \\ nil) do
    android_dir = android_dir || default_android_dir()
    find_manifest_in_dir(android_dir)
  end

  @doc false
  @spec find_manifest_in_dir(String.t()) :: String.t() | nil
  def find_manifest_in_dir(dir) do
    search_patterns = [
      Path.join(dir, "src/main/AndroidManifest.xml"),
      Path.join(dir, "app/src/main/AndroidManifest.xml")
    ]

    Enum.find(search_patterns, &File.exists?/1) ||
      Path.wildcard(Path.join(dir, "**/AndroidManifest.xml"))
      |> List.first()
  end

  @doc """
  Find Java/Kotlin source files in the Android project.

  Searches both common Android project layouts for .java and .kt files.
  """
  @spec find_java_files(String.t() | nil) :: [String.t()]
  def find_java_files(android_dir \\ nil) do
    android_dir = android_dir || default_android_dir()

    search_dirs =
      [
        Path.join(android_dir, "src/main/java"),
        Path.join(android_dir, "app/src/main/java"),
        Path.join(android_dir, "src/main/kotlin"),
        Path.join(android_dir, "app/src/main/kotlin")
      ]
      |> Enum.filter(&File.dir?/1)

    Enum.flat_map(search_dirs, fn dir ->
      Path.wildcard(Path.join(dir, "**/*.{java,kt}"))
    end)
  end

  @doc false
  @spec find_bridge_target(String.t() | nil) :: String.t() | nil
  def find_bridge_target(android_dir \\ nil) do
    java_files = find_java_files(android_dir)

    main_activity =
      Enum.find(java_files, fn path ->
        String.contains?(Path.basename(path), "MainActivity")
      end)

    application_class =
      Enum.find(java_files, fn path ->
        basename = Path.basename(path)

        String.contains?(basename, "Application") and
          (String.ends_with?(basename, ".java") or String.ends_with?(basename, ".kt"))
      end)

    main_activity || application_class
  end

  @doc """
  Add DalaBridge.init() call to the given Java/Kotlin file.

  Inserts the init call into the onCreate method.

  Returns `:ok` on success, `{:error, reason}` on failure.
  """
  @spec add_dala_bridge_init(String.t()) :: :ok | {:error, String.t()}
  def add_dala_bridge_init(file_path) do
    content = File.read!(file_path)
    basename = Path.basename(file_path)
    is_kotlin = String.ends_with?(basename, ".kt")

    if bridge_init_in_content?(content) do
      :ok
    else
      cond do
        is_kotlin and String.contains?(content, "fun onCreate") ->
          insert_bridge_init_kotlin(file_path, content)

        not is_kotlin and String.contains?(content, "void onCreate") ->
          insert_bridge_init_java(file_path, content)

        true ->
          {:error, "No onCreate method found in #{basename}"}
      end
    end
  end

  @doc false
  @spec bridge_init_present?(String.t()) :: boolean()
  def bridge_init_present?(file_path) when is_binary(file_path) do
    case File.read(file_path) do
      {:ok, content} -> bridge_init_in_content?(content)
      _ -> false
    end
  end

  defp bridge_init_in_content?(content) when is_binary(content) do
    String.contains?(content, "DalaBridge.init()")
  end

  @doc false
  @spec manifest_has_permission?(String.t(), String.t(), keyword()) :: boolean()
  def manifest_has_permission?(manifest_path, permission, opts \\ []) do
    manifest_path
    |> manifest_content()
    |> manifest_has_permission_in_content?(permission, opts)
  end

  @doc false
  @spec manifest_has_feature?(String.t(), String.t()) :: boolean()
  def manifest_has_feature?(manifest_path, feature) do
    content = manifest_content(manifest_path)
    feature_tag(content, feature) != nil
  end

  @doc false
  @spec add_permissions(String.t(), [String.t() | {String.t(), keyword()}]) :: result()
  def add_permissions(manifest_path, permissions) do
    with {:ok, content} <- read_manifest(manifest_path) do
      specs = Enum.map(permissions, &permission_spec/1)

      {updated, added, updated_entries} =
        Enum.reduce(specs, {content, [], []}, fn {permission, opts}, {acc, added, updated} ->
          if manifest_has_permission_in_content?(acc, permission, opts) do
            {acc, added, updated}
          else
            existing_tag = permission_tag_in_content(acc, permission)

            cond do
              existing_tag != nil and Keyword.has_key?(opts, :max_sdk_version) ->
                replacement = permission_xml(permission, opts)
                new_acc = String.replace(acc, existing_tag, replacement, global: false)
                {new_acc, added, [permission | updated]}

              existing_tag != nil ->
                {acc, added, updated}

              true ->
                case insert_before_manifest_end(acc, "    " <> permission_xml(permission, opts)) do
                  nil -> {acc, added, updated}
                  new_acc -> {new_acc, [permission | added], updated}
                end
            end
          end
        end)

      cond do
        updated != [] ->
          write_manifest(manifest_path, updated, added, updated_entries)

        added != [] ->
          write_manifest(manifest_path, updated, added, updated_entries)

        true ->
          {:ok, ""}
      end
    end
  end

  @doc false
  @spec add_features(String.t(), [{String.t(), String.t()}]) :: result()
  def add_features(manifest_path, features) do
    with {:ok, content} <- read_manifest(manifest_path) do
      {updated, added} =
        Enum.reduce(features, {content, []}, fn {feature, required}, {acc, added} ->
          if feature_tag(acc, feature) do
            {acc, added}
          else
            line =
              ~s(    <uses-feature android:name="#{feature}" android:required="#{required}" />)

            case insert_before_manifest_end(acc, line) do
              nil -> {acc, added}
              new_acc -> {new_acc, [feature | added]}
            end
          end
        end)

      if added != [] do
        case File.write(manifest_path, updated) do
          :ok ->
            names = Enum.map(added, &String.replace(&1, "android.hardware.", ""))
            {:ok, "Added features: #{Enum.join(Enum.reverse(names), ", ")}"}

          {:error, reason} ->
            {:error, "Failed to modify #{manifest_path}: #{inspect(reason)}"}
        end
      else
        {:ok, ""}
      end
    end
  end

  @doc """
  Print setup instructions without making changes.
  """
  @spec print_instructions() :: :ok
  def print_instructions do
    IO.puts("""
    Android Bluetooth/WiFi Setup Instructions
    ==========================================

    1. Ensure you have an Android project with AndroidManifest.xml
    2. Run the setup task:

       mix dala.setup_bluetooth_wifi --platform android

    3. Or manually add permissions to your AndroidManifest.xml:

       <uses-permission android:name="android.permission.BLUETOOTH" />
       <uses-permission android:name="android.permission.BLUETOOTH_ADMIN" />
       <uses-permission android:name="android.permission.BLUETOOTH_SCAN" />
       <uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
       <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
       <uses-permission android:name="android.permission.ACCESS_WIFI_STATE" />
       <uses-permission android:name="android.permission.CHANGE_WIFI_STATE" />
       <uses-feature android:name="android.hardware.bluetooth_le" android:required="false" />

    4. Add DalaBridge.init() to your MainActivity:

       // Java:
       @Override
       protected void onCreate(Bundle savedInstanceState) {
           super.onCreate(savedInstanceState);
           DalaBridge.init();
       }

       // Kotlin:
       override fun onCreate(savedInstanceState: Bundle?) {
           super.onCreate(savedInstanceState)
           DalaBridge.init()
       }

    5. Request Bluetooth permissions at runtime (Android 12+):

       # In your Elixir code:
       Dala.Permissions.request(socket, :bluetooth)

    Required permissions (added automatically by setup):
    - BLUETOOTH / BLUETOOTH_ADMIN (legacy, Android 11 and below)
    - BLUETOOTH_SCAN / BLUETOOTH_CONNECT (Android 12+)
    - ACCESS_FINE_LOCATION (needed for BLE scanning)
    - ACCESS_WIFI_STATE / CHANGE_WIFI_STATE (WiFi functionality)
    """)

    :ok
  end

  @doc false
  @spec default_android_dir(String.t() | nil) :: String.t()
  def default_android_dir(project_root \\ nil) do
    root =
      case project_root do
        value when is_binary(value) and value != "" ->
          value

        _ ->
          case Application.get_env(:dala, :project_root) do
            value when is_binary(value) and value != "" -> value
            _ -> File.cwd!()
          end
      end

    Path.join(Path.expand(root), "android")
  end

  # ── Bridge init insertion ────────────────────────────────────────────────────

  defp insert_bridge_init_java(file_path, content) do
    updated =
      String.replace(
        content,
        "super.onCreate(savedInstanceState);",
        "super.onCreate(savedInstanceState);\n        DalaBridge.init();",
        global: false
      )

    case File.write(file_path, updated) do
      :ok -> :ok
      {:error, reason} -> {:error, "Failed to modify #{file_path}: #{inspect(reason)}"}
    end
  rescue
    e -> {:error, "Failed to modify #{file_path}: #{inspect(e)}"}
  end

  defp insert_bridge_init_kotlin(file_path, content) do
    updated =
      String.replace(
        content,
        "super.onCreate(savedInstanceState)",
        "super.onCreate(savedInstanceState)\n        DalaBridge.init()",
        global: false
      )

    case File.write(file_path, updated) do
      :ok -> :ok
      {:error, reason} -> {:error, "Failed to modify #{file_path}: #{inspect(reason)}"}
    end
  rescue
    e -> {:error, "Failed to modify #{file_path}: #{inspect(e)}"}
  end

  # ── Manifest helpers ────────────────────────────────────────────────────────

  defp require_manifest(android_dir) do
    case find_manifest_in_dir(android_dir) do
      nil -> {:error, "No AndroidManifest.xml found in #{android_dir}"}
      path -> {:ok, path}
    end
  end

  defp read_manifest(manifest_path) do
    case File.read(manifest_path) do
      {:ok, content} -> {:ok, content}
      {:error, reason} -> {:error, "Failed to modify #{manifest_path}: #{inspect(reason)}"}
    end
  end

  defp write_manifest(manifest_path, updated, added, updated_entries) do
    case File.write(manifest_path, updated) do
      :ok ->
        updated_message =
          if updated_entries != [] do
            "Updated permissions: #{updated_entries |> Enum.reverse() |> Enum.map(&short_permission/1) |> Enum.join(", ")}"
          end

        added_message =
          if added != [] do
            "Added permissions: #{added |> Enum.reverse() |> Enum.map(&short_permission/1) |> Enum.join(", ")}"
          end

        messages = [updated_message, added_message] |> Enum.reject(&is_nil/1)

        {:ok, Enum.join(messages, "\n")}

      {:error, reason} ->
        {:error, "Failed to modify #{manifest_path}: #{inspect(reason)}"}
    end
  end

  defp short_permission(permission), do: String.replace(permission, "android.permission.", "")

  defp permission_spec(permission) when is_binary(permission), do: {permission, []}

  defp permission_spec({permission, opts}) when is_binary(permission) and is_list(opts),
    do: {permission, opts}

  defp permission_xml(permission, opts) do
    attrs =
      case Keyword.get(opts, :max_sdk_version) do
        nil -> ~s(android:name="#{permission}")
        max_sdk -> ~s(android:name="#{permission}" android:maxSdkVersion="#{max_sdk}")
      end

    ~s(<uses-permission #{attrs} />)
  end

  defp permission_tag_in_content(content, permission) do
    pattern =
      Regex.compile!(
        "<uses-permission\\b[^>]*android:name=\"#{Regex.escape(permission)}\"[^>]*/?>"
      )

    case Regex.run(pattern, strip_comments(content)) do
      [tag | _] -> tag
      _ -> nil
    end
  end

  defp feature_tag(content, feature) do
    pattern =
      Regex.compile!("<uses-feature\\b[^>]*android:name=\"#{Regex.escape(feature)}\"[^>]*/?>")

    case Regex.run(pattern, strip_comments(content)) do
      [tag | _] -> tag
      _ -> nil
    end
  end

  defp manifest_has_permission_in_content?(content, permission, opts) do
    tag = permission_tag_in_content(content, permission)

    case {tag, Keyword.fetch(opts, :max_sdk_version)} do
      {nil, _} -> false
      {_tag, :error} -> true
      {tag, {:ok, max_sdk}} -> String.contains?(tag, ~s(android:maxSdkVersion="#{max_sdk}"))
    end
  end

  defp manifest_content(manifest_path) do
    case File.read(manifest_path) do
      {:ok, content} -> content
      _ -> ""
    end
  end

  defp strip_comments(content) do
    Regex.replace(Regex.compile!("<!--.*?-->", "s"), content, "")
  end

  defp insert_before_manifest_end(content, line) do
    if String.contains?(content, "</manifest>") do
      String.replace(content, "</manifest>", line <> "\n</manifest>", global: false)
    end
  end

  defp join_messages(messages) do
    messages
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n")
  end
end

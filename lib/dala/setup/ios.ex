defmodule Dala.Setup.Ios do
  @moduledoc """
  iOS Bluetooth/WiFi/storage setup automation for Dala.

  This module provides automated setup for iOS project requirements by
  configuring the Xcode project with required files, frameworks, and
  Info.plist entries.

  ## Usage

  From the command line (via Mix task):

      mix dala.setup_ios_bluetooth
      mix dala.setup_ios_bluetooth --check

  From Elixir code:

      Dala.Setup.Ios.setup_bluetooth()
      Dala.Setup.Ios.setup_bluetooth("/path/to/ios/directory")
      Dala.Setup.Ios.check("/path/to/ios/directory")
      Dala.Setup.Ios.setup_storage()

  Project-relative defaults target `File.cwd!()/ios` (or
  `Application.get_env(:dala, :project_root)`). Setup assets are shipped under
  the package's `priv/setup/` directory.

  ## What it does

  1. Finds the Xcode project or workspace in the ios/ directory
  2. Adds Bluetooth files to the Xcode project:
     - DalaBluetoothManager.h
     - DalaBluetoothManager.m
     - DalaBluetoothCInterface.m
     - DalaBluetooth.swift
  3. Links CoreBluetooth.framework
  4. Adds required keys to Info.plist:
     - NSBluetoothAlwaysUsageDescription
     - NSBluetoothPeripheralUsageDescription
     - NSLocalNetworkUsageDescription
     - NSBonjourServices
     - UIBackgroundModes (bluetooth-central)
  5. Patches AppDelegate to call DalaBluetoothBridge.ensureLinked()
  6. Verifies the setup

  ### Storage requirements

  `setup_storage/1` ensures `UIFileSharingEnabled` and
  `NSPhotoLibraryAddUsageDescription` in Info.plist.

  ## Prerequisites

  - Xcode project must exist in the ios/ directory
  - Ruby is preferred (for pbxproj modification); sed fallback if unavailable
  - plutil or PlistBuddy must be available for full script setup
  """

  @type result :: {:ok, String.t()} | {:error, String.t()}

  @bluetooth_files [
    "DalaBluetoothManager.h",
    "DalaBluetoothManager.m",
    "DalaBluetoothCInterface.m",
    "DalaBluetooth.swift"
  ]

  @storage_plist_requirements [
    {"UIFileSharingEnabled", true, :boolean},
    {"NSPhotoLibraryAddUsageDescription",
     "This app needs access to the photo library to save photos and videos.", :string}
  ]

  @doc """
  Run the iOS Bluetooth/WiFi setup script.

  Returns `{:ok, message}` on success, `{:error, reason}` on failure.
  """
  @spec setup_bluetooth(String.t() | nil) :: result()
  def setup_bluetooth(ios_dir \\ nil) do
    run_script(ios_dir, [])
  end

  @doc """
  Verify the current iOS Bluetooth/WiFi setup without making changes.

  Returns `{:ok, message}` if all checks pass, `{:error, reason}` otherwise.
  """
  @spec check(String.t() | nil) :: result()
  def check(ios_dir \\ nil) do
    run_script(ios_dir, ["--check"])
  end

  @doc """
  Apply iOS storage-related Info.plist requirements.

  Ensures `UIFileSharingEnabled` and `NSPhotoLibraryAddUsageDescription` are
  present in the project's Info.plist. Idempotent.
  """
  @spec setup_storage(String.t() | nil) :: result()
  def setup_storage(ios_dir \\ nil) do
    ios_dir = ios_dir || default_ios_dir()
    apply_plist_requirements(ios_dir, @storage_plist_requirements)
  end

  @doc "Check iOS storage-related Info.plist requirements without changes."
  @spec check_storage(String.t() | nil) :: result()
  def check_storage(ios_dir \\ nil) do
    ios_dir = ios_dir || default_ios_dir()

    case check_plist_requirements(ios_dir, @storage_plist_requirements) do
      {:ok, message} -> {:ok, message}
      {:missing, detail, _fix} -> {:error, detail}
    end
  end

  @doc """
  Copy missing Bluetooth bridge source files from the Dala package into the
  given iOS project directory.
  """
  @spec install_bluetooth_files(String.t() | nil) :: result()
  def install_bluetooth_files(ios_dir \\ nil) do
    ios_dir = ios_dir || default_ios_dir()
    source_dir = package_ios_dir()

    missing_in_project =
      Enum.reject(@bluetooth_files, fn file -> File.exists?(Path.join(ios_dir, file)) end)

    missing_in_source =
      Enum.reject(missing_in_project, fn file -> File.exists?(Path.join(source_dir, file)) end)

    cond do
      not File.dir?(ios_dir) ->
        {:error, "iOS directory not found at #{ios_dir}"}

      missing_in_source != [] ->
        {:error,
         "Bluetooth source files not found in Dala package at #{source_dir}: #{Enum.join(missing_in_source, ", ")}"}

      missing_in_project == [] ->
        {:ok, "Bluetooth bridge files already present"}

      true ->
        result =
          Enum.reduce_while(missing_in_project, {:ok, []}, fn file, {:ok, copied} ->
            case File.cp(Path.join(source_dir, file), Path.join(ios_dir, file)) do
              :ok -> {:cont, {:ok, [file | copied]}}
              {:error, reason} -> {:halt, {:error, "Failed to copy #{file}: #{inspect(reason)}"}}
            end
          end)

        case result do
          {:ok, copied} ->
            {:ok, "Copied Bluetooth bridge files: #{copied |> Enum.reverse() |> Enum.join(", ")}"}

          {:error, reason} ->
            {:error, reason}
        end
    end
  end

  @doc false
  @spec find_info_plist(String.t()) :: String.t() | nil
  def find_info_plist(ios_dir) do
    ios_dir
    |> Path.join("**/Info.plist")
    |> Path.wildcard()
    |> Enum.reject(&String.contains?(&1, "/build/"))
    |> Enum.sort()
    |> List.first()
  end

  @doc false
  @spec check_plist_requirements(String.t(), list()) ::
          {:ok, String.t()} | {:missing, String.t(), String.t()}
  def check_plist_requirements(ios_dir, requirements) do
    case find_info_plist(ios_dir) do
      nil ->
        {:missing, "No Info.plist found in #{ios_dir}",
         "Ensure the iOS project contains an Info.plist"}

      plist_path ->
        content = File.read!(plist_path)

        missing =
          Enum.reject(requirements, fn {key, _value, _type} ->
            plist_key_present?(content, key)
          end)

        if missing == [] do
          {:ok, "Info.plist keys present"}
        else
          keys = Enum.map_join(missing, ", ", &elem(&1, 0))

          {:missing, "Missing Info.plist keys: #{keys}",
           "Run mix dala.setup_bluetooth_wifi --platform ios"}
        end
    end
  end

  @doc false
  @spec apply_plist_requirements(String.t(), list()) :: result()
  def apply_plist_requirements(ios_dir, requirements) do
    case find_info_plist(ios_dir) do
      nil ->
        {:error, "No Info.plist found in #{ios_dir}"}

      plist_path ->
        content = File.read!(plist_path)

        {updated, added} =
          Enum.reduce(requirements, {content, []}, fn {key, value, type}, {acc, added} ->
            if plist_key_present?(acc, key) do
              {acc, added}
            else
              {insert_plist_key(acc, key, value, type), [key | added]}
            end
          end)

        missing_after =
          Enum.reject(requirements, fn {key, _value, _type} ->
            plist_key_present?(updated, key)
          end)

        cond do
          missing_after != [] ->
            {:error,
             "Unable to add Info.plist keys: #{Enum.map_join(missing_after, ", ", &elem(&1, 0))}"}

          added == [] ->
            {:ok, "Info.plist already configured"}

          true ->
            case File.write(plist_path, updated) do
              :ok ->
                {:ok, "Added Info.plist keys: #{added |> Enum.reverse() |> Enum.join(", ")}"}

              {:error, reason} ->
                {:error, "Failed to write #{plist_path}: #{inspect(reason)}"}
            end
        end
    end
  end

  @doc """
  Check if Bluetooth files are present in the ios/ directory.
  """
  @spec bluetooth_files_present?(String.t() | nil) :: boolean()
  def bluetooth_files_present?(ios_dir \\ nil) do
    ios_dir = ios_dir || default_ios_dir()

    Enum.all?(@bluetooth_files, fn file ->
      File.exists?(Path.join(ios_dir, file))
    end)
  end

  @doc """
  Check if an Xcode project exists in the given directory.
  """
  @spec xcode_project_exists?(String.t() | nil) :: boolean()
  def xcode_project_exists?(ios_dir \\ nil) do
    ios_dir = ios_dir || default_ios_dir()

    case find_xcode_project(ios_dir) do
      {:ok, _path} -> true
      {:error, _} -> false
    end
  end

  @doc """
  Find the Xcode project or workspace in the given directory.
  """
  @spec find_xcode_project(String.t() | nil) :: {:ok, String.t()} | {:error, String.t()}
  def find_xcode_project(ios_dir \\ nil) do
    ios_dir = ios_dir || default_ios_dir()

    # Look for .xcworkspace first (preferred for CocoaPods)
    case Path.wildcard(Path.join(ios_dir, "**/*.xcworkspace")) do
      [workspace | _] ->
        {:ok, workspace}

      [] ->
        # Look for .xcodeproj
        case Path.wildcard(Path.join(ios_dir, "**/*.xcodeproj")) do
          [project | _] -> {:ok, project}
          [] -> {:error, "No Xcode project or workspace found in #{ios_dir}"}
        end
    end
  end

  @doc """
  Print setup instructions without running the script.
  """
  @spec print_instructions() :: :ok
  def print_instructions do
    instructions = """
    iOS Bluetooth/WiFi Setup Instructions
    =====================================

    1. Ensure you have an Xcode project in your ios/ directory
    2. Run the setup script:

       mix dala.setup_ios_bluetooth

    3. Or manually run the packaged script:

       bash priv/setup/ios_setup.sh path/to/ios

    4. After setup, open your Xcode project and verify:
       - Bluetooth files are added to the project
       - CoreBluetooth.framework is linked
       - Info.plist contains Bluetooth usage descriptions

    5. Initialize the Bluetooth manager in your AppDelegate:

       import CoreBluetooth

       // In your AppDelegate or early in app lifecycle:
       DalaBluetoothBridge.ensureLinked()

    6. Request Bluetooth permissions in your Elixir code:

       # Check Bluetooth state
       bluetooth_state = Dala.Bluetooth.state()

       case bluetooth_state do
         :powered_on ->
           Dala.Bluetooth.start_scan(socket)
         :unauthorized ->
           # Request permission via Dala.Permissions
           Dala.Permissions.request(socket, :bluetooth)
         other_state ->
           IO.puts("Bluetooth state: " <> to_string(other_state))
       end

    Required Info.plist keys (added automatically by script):
    - NSBluetoothAlwaysUsageDescription
    - NSBluetoothPeripheralUsageDescription
    - NSLocalNetworkUsageDescription
    - NSBonjourServices
    - UIBackgroundModes (bluetooth-central)

    AppDelegate initialization (added automatically by script):
    - DalaBluetoothBridge.ensureLinked() in didFinishLaunchingWithOptions
    - For SwiftUI apps: DalaAppDelegate.swift with UIApplicationDelegateAdaptor
    """

    IO.puts(instructions)
  end

  @doc false
  @spec package_ios_dir() :: String.t()
  def package_ios_dir do
    Path.join([:code.priv_dir(:dala), "setup", "ios"]) |> Path.expand()
  end

  @doc false
  @spec default_ios_dir() :: String.t()
  def default_ios_dir do
    Path.join(default_project_root(), "ios") |> Path.expand()
  end

  # Private functions

  defp run_script(ios_dir, extra_args) do
    ios_dir = ios_dir || default_ios_dir()
    script_path = script_path()

    if !File.exists?(script_path) do
      {:error, "Setup script not found at #{script_path} (#{inspect(script_path)})"}
    else
      args = [script_path] ++ extra_args ++ [ios_dir]

      case System.cmd("bash", args, stderr_to_stdout: true) do
        {output, 0} ->
          {:ok, output}

        {output, _exit_code} ->
          {:error, output}
      end
    end
  end

  defp script_path do
    Path.join([:code.priv_dir(:dala), "setup", "ios_setup.sh"]) |> Path.expand()
  end

  defp default_project_root do
    case Application.get_env(:dala, :project_root) do
      root when is_binary(root) and root != "" -> root
      _ -> File.cwd!()
    end
  end

  defp plist_key_present?(content, key) do
    tag = "<key>\\s*#{Regex.escape(key)}\\s*</key>"
    Regex.match?(Regex.compile!(tag), content)
  end

  defp insert_plist_key(content, key, value, type) do
    snippet = plist_snippet(key, value, type)
    parts = String.split(content, "</dict>")

    if length(parts) < 2 do
      content
    else
      before = parts |> Enum.drop(-1) |> Enum.join("</dict>")
      after_last = List.last(parts)
      before <> "\n\t" <> snippet <> "\n</dict>" <> after_last
    end
  end

  defp plist_snippet(key, value, :string) do
    "<key>#{escape_xml(key)}</key>\n\t<string>#{escape_xml(to_string(value))}</string>"
  end

  defp plist_snippet(key, value, :boolean) do
    "<key>#{escape_xml(key)}</key>\n\t#{if value, do: "<true/>", else: "<false/>"}"
  end

  defp plist_snippet(key, values, :array) when is_list(values) do
    items =
      Enum.map_join(values, "\n", fn item ->
        "\t\t<string>#{escape_xml(to_string(item))}</string>"
      end)

    "<key>#{escape_xml(key)}</key>\n\t<array>\n#{items}\n\t</array>"
  end

  defp escape_xml(value) do
    value
    |> to_string()
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
    |> String.replace("'", "&apos;")
  end
end

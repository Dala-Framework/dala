defmodule Dala.Setup do
  @moduledoc """
  Setup checks, fixes, and runtime diagnostics for Dala features.

  `Dala.Setup` combines:

    * a feature requirement model (`requirements/1`, `check/2`, `apply/2`)
      covering `:bluetooth`, `:wifi`, and `:storage` project/runtime setup
    * runtime diagnostics and convenience helpers for Bluetooth, WiFi, and
      storage (`check_bluetooth/0`, `check_wifi/0`, `diagnostic/0`,
      `print_diagnostic/0`, and permission helpers)

  Feature checks return normalized requirement result maps with status
  (`:ok`, `:missing`, `:unsupported`, `:error`), details, and actionable fix
  text. Project setup targets the current project (`File.cwd!()`) or a supplied
  `:project_root` option, rather than the Dala dependency directory.
  """

  defdelegate check_bluetooth(), to: Dala.Setup.Setup
  defdelegate check_wifi(), to: Dala.Setup.Setup
  defdelegate ensure_bluetooth_permissions(socket), to: Dala.Setup.Setup
  defdelegate ensure_wifi_permissions(socket), to: Dala.Setup.Setup
  defdelegate diagnostic(), to: Dala.Setup.Setup
  defdelegate print_diagnostic(), to: Dala.Setup.Setup
  defdelegate print_diagnostic(output), to: Dala.Setup.Setup
  defdelegate requirements(feature), to: Dala.Setup.Setup
  defdelegate requirements(feature, opts), to: Dala.Setup.Setup
  defdelegate check(feature), to: Dala.Setup.Setup
  defdelegate check(feature, opts), to: Dala.Setup.Setup
  defdelegate apply(feature), to: Dala.Setup.Setup
  defdelegate apply(feature, opts), to: Dala.Setup.Setup
end

defmodule Dala.Setup.Setup do
  @moduledoc """
  Setup requirement checks/apply and runtime setup helpers.

  This module provides functions that can be called from your app's startup
  code to ensure Bluetooth, WiFi, and storage are properly configured and
  available, plus project setup checks used by the Mix task/CLI.

  ## Usage

  In your app's `Dala.App` module or in a screen's `mount/3`:

      def mount(_params, _session, socket) do
        # Check and request permissions at startup
        Dala.Setup.ensure_bluetooth_permissions(socket)
        Dala.Setup.ensure_wifi_permissions(socket)

        {:ok, socket}
      end

  Project setup checks can be run from Elixir:

      {:ok, result} = Dala.Setup.check(:bluetooth, project_root: File.cwd!())
      {:ok, result} = Dala.Setup.apply(:storage, project_root: File.cwd!())

  ## Platform Notes

  - **iOS**: Requires usage descriptions in Info.plist (see `mix dala.setup_bluetooth_wifi`)
  - **Android**: Requires permissions in AndroidManifest.xml and runtime permission requests
  """

  alias Dala.Setup.Catalog
  alias Dala.Setup.Requirement

  @doc """
  Check if Bluetooth is available and properly configured.

  Returns:
      {:ok, state} - Bluetooth is available, returns current state
      {:error, reason} - Bluetooth is not available or not configured
  """
  @spec check_bluetooth() :: {:ok, Dala.Hardware.Bluetooth.state()} | {:error, term()}
  def check_bluetooth do
    case apply(Dala.Hardware.Bluetooth, :state, []) do
      :unsupported -> {:error, :bluetooth_not_supported}
      :unauthorized -> {:error, :bluetooth_permission_denied}
      state -> {:ok, state}
    end
  rescue
    _ -> {:error, :bluetooth_nif_not_available}
  end

  @doc """
  Check if WiFi is available and properly configured.

  Returns:
      {:ok, info} - WiFi is available, returns current network info
      {:error, reason} - WiFi is not available or not configured
  """
  @spec check_wifi() :: {:ok, map()} | {:error, term()}
  def check_wifi do
    case apply(Dala.Connectivity.Wifi, :current_network, []) do
      %{connected: true} = info -> {:ok, info}
      %{connected: false} -> {:ok, %{connected: false}}
      _ -> {:error, :wifi_not_available}
    end
  rescue
    _ -> {:error, :wifi_nif_not_available}
  end

  @doc """
  Ensure Bluetooth permissions are granted.

  On Android, this will trigger a runtime permission request if needed.
  On iOS, this checks if the permission is granted (must be configured in Info.plist).

  Returns the updated socket.
  """
  @spec ensure_bluetooth_permissions(Dala.Socket.t()) :: Dala.Socket.t()
  def ensure_bluetooth_permissions(socket) do
    apply(Dala.Permissions, :request, [socket, :bluetooth])
  end

  @doc """
  Ensure WiFi permissions are granted (Android only).

  On Android, WiFi scanning requires location permission.
  On iOS, WiFi info access is limited and may not require explicit permission.

  Returns the updated socket.
  """
  @spec ensure_wifi_permissions(Dala.Socket.t()) :: Dala.Socket.t()
  def ensure_wifi_permissions(socket) do
    apply(Dala.Permissions, :request, [socket, :wifi])
  end

  @doc """
  List setup requirement descriptors for a feature (`:bluetooth`, `:wifi`,
  `:storage`, or `:all`).

  Returns `{:ok, requirements}` or `{:error, {:unknown_feature, feature}}`.
  """
  @spec requirements(atom(), keyword()) ::
          {:ok, [map()]} | {:error, {:unknown_feature, atom()}}
  def requirements(feature \\ :all, opts \\ []) do
    case Catalog.requirements(feature) do
      {:error, _} = error ->
        error

      requirements ->
        filtered = filter_requirements(requirements, opts)

        descriptors =
          Enum.map(filtered, fn requirement ->
            Map.take(requirement, [:id, :feature, :platform, :scope, :description, :fix])
          end)

        {:ok, descriptors}
    end
  end

  @doc """
  Check setup requirements for a feature.

  Options:
    * `:project_root` — target project directory (defaults to cwd)
    * `:platform` — `:ios`, `:android`, or `:all` (defaults to `:all`)
    * `:scope` — `:project`, `:runtime`, or `:all` (defaults to `:all`)

  Returns `{:ok, %{feature: feature, status: status, requirements: [...]}}` or
  `{:error, {:unknown_feature, feature}}`.
  """
  @spec check(atom(), keyword()) :: {:ok, map()} | {:error, {:unknown_feature, atom()}}
  def check(feature \\ :all, opts \\ []) do
    case Catalog.requirements(feature) do
      {:error, _} = error ->
        error

      requirements ->
        filtered = filter_requirements(requirements, opts)
        context = build_context(opts)
        results = Enum.map(filtered, &Requirement.evaluate(&1, context))

        {:ok, %{feature: feature, status: aggregate_status(results), requirements: results}}
    end
  end

  @doc """
  Apply missing setup requirements for a feature and re-check the result.

  Options are the same as `check/2`. Returns `{:ok, result}` with `:applied`
  and `:errors` keys, or `{:error, {:unknown_feature, feature}}`.
  """
  @spec apply(atom(), keyword()) :: {:ok, map()} | {:error, {:unknown_feature, atom()}}
  def apply(feature \\ :all, opts \\ []) do
    case Catalog.requirements(feature) do
      {:error, _} = error ->
        error

      requirements ->
        filtered = filter_requirements(requirements, opts)

        if Keyword.get(opts, :check_only, false) do
          with {:ok, result} <- check(feature, opts) do
            {:ok, Map.put(result, :applied, []) |> Map.put(:errors, [])}
          end
        else
          {:ok, initial} = check(feature, opts)
          initial_by_id = Map.new(initial.requirements, &{&1.id, &1})
          context = build_context(opts)

          {applied, errors} =
            Enum.reduce(filtered, {[], []}, fn requirement, {applied, errors} ->
              case Map.get(initial_by_id, requirement.id) do
                %{status: :missing} ->
                  case Requirement.apply(requirement, context) do
                    :ok -> {[requirement.id | applied], errors}
                    {:error, reason} -> {applied, [{requirement.id, reason} | errors]}
                  end

                _other ->
                  {applied, errors}
              end
            end)

          {:ok, after_check} = check(feature, opts)
          errors = Enum.reverse(errors)

          requirements_after =
            Enum.map(after_check.requirements, fn result ->
              case List.keyfind(errors, result.id, 0) do
                nil ->
                  result

                {_id, reason} ->
                  %{result | status: :error, detail: detail_string(reason), fix: result.fix}
              end
            end)

          result =
            Map.merge(after_check, %{
              requirements: requirements_after,
              status: aggregate_status(requirements_after),
              applied: Enum.reverse(applied),
              errors: errors
            })

          {:ok, result}
        end
    end
  end

  @doc """
  Run a full diagnostic of Bluetooth, WiFi, and storage setup.

  Returns a map with the status of each component.
  """
  @spec diagnostic() :: map()
  def diagnostic do
    %{
      bluetooth: bluetooth_diagnostic(),
      wifi: wifi_diagnostic(),
      storage: storage_diagnostic()
    }
  end

  @doc """
  Print a human-readable diagnostic report to the console.

  Uses runtime-safe output (`IO.puts/1`, or the supplied output function) and
  does not depend on Mix being loaded.
  """
  @spec print_diagnostic((String.t() -> any())) :: :ok
  def print_diagnostic(output \\ &IO.puts/1) when is_function(output, 1) do
    diag = diagnostic()

    output.("""
    ╔══════════════════════════════════════════════════════╗
    ║       Dala Bluetooth/WiFi/Storage Diagnostic         ║
    ╚══════════════════════════════════════════════════════╝
    """)

    output.("Bluetooth:")
    bt = diag.bluetooth

    if bt.available do
      output.("  ✓ Available (state: #{bt.state})")

      if bt.permission == :granted do
        output.("  ✓ Permission granted")
      else
        output.("  ✗ Permission: #{bt.permission}")
      end
    else
      output.("  ✗ Not available")

      if bt[:error] do
        output.("    Error: #{bt.error}")
      end
    end

    output.("")

    output.("WiFi:")
    wifi = diag.wifi

    if wifi.available do
      if wifi.connected do
        output.("  ✓ Connected to #{wifi.ssid} (#{wifi.ip})")
      else
        output.("  ✓ Available but not connected")
      end
    else
      output.("  ✗ Not available")

      if wifi[:error] do
        output.("    Error: #{wifi.error}")
      end
    end

    output.("")
    output.("Storage:")
    storage = diag.storage

    if storage.available do
      output.("  ✓ Locations available")

      if storage.writable do
        output.("  ✓ Locations writable")
      else
        output.("  ✗ Some locations are not writable")
      end
    else
      output.("  ✗ Not available")

      if storage[:error] do
        output.("    Error: #{storage.error}")
      end
    end

    :ok
  end

  defp bluetooth_diagnostic do
    case check_bluetooth() do
      {:ok, state} ->
        %{
          available: true,
          state: state,
          permission: :granted
        }

      {:error, :bluetooth_permission_denied} ->
        %{
          available: true,
          state: :unauthorized,
          permission: :denied
        }

      {:error, :bluetooth_not_supported} ->
        %{
          available: false,
          state: :unsupported,
          permission: :not_applicable
        }

      {:error, :bluetooth_nif_not_available} ->
        %{
          available: false,
          state: :unknown,
          permission: :unknown,
          error: "NIF not available - check native build"
        }
    end
  end

  defp wifi_diagnostic do
    case check_wifi() do
      {:ok, %{connected: true} = info} ->
        %{
          available: true,
          connected: true,
          ssid: info[:ssid],
          ip: info[:ip]
        }

      {:ok, %{connected: false}} ->
        %{
          available: true,
          connected: false
        }

      {:error, :wifi_not_available} ->
        %{
          available: false,
          connected: false
        }

      {:error, :wifi_nif_not_available} ->
        %{
          available: false,
          connected: false,
          error: "NIF not available - check native build"
        }
    end
  end

  defp storage_diagnostic do
    locations = [:temp, :documents, :cache, :app_support]

    details =
      Enum.map(locations, fn location ->
        case Dala.Storage.resolve_dir(location) do
          {:ok, path} ->
            probe = {location, ".dala_diag_probe_#{System.unique_integer([:positive])}"}

            case Dala.Storage.write(probe, "ok") do
              {:ok, _probe_path} ->
                _ = Dala.Storage.delete(probe)
                %{location: location, available: true, writable: true, path: path}

              {:error, reason} ->
                %{
                  location: location,
                  available: true,
                  writable: false,
                  path: path,
                  error: detail_string(reason)
                }
            end

          {:error, reason} ->
            %{
              location: location,
              available: false,
              writable: false,
              error: detail_string(reason)
            }
        end
      end)

    available = Enum.all?(details, & &1.available)
    writable = Enum.all?(details, & &1.writable)

    if available and writable do
      %{available: true, writable: true, locations: details}
    else
      %{
        available: available,
        writable: writable,
        locations: details,
        error: "storage locations unavailable or not writable"
      }
    end
  end

  defp filter_requirements(requirements, opts) do
    platform = Keyword.get(opts, :platform, :all)
    scope = Keyword.get(opts, :scope, :all)

    Enum.filter(requirements, fn requirement ->
      scope_match?(requirement, scope) and platform_match?(requirement, platform)
    end)
  end

  defp scope_match?(_requirement, :all), do: true
  defp scope_match?(requirement, scope), do: requirement.scope == scope

  defp platform_match?(_requirement, :all), do: true
  defp platform_match?(%{scope: :runtime}, _platform), do: true
  defp platform_match?(requirement, platform), do: requirement.platform in [platform, :all]

  defp build_context(opts) do
    %{
      project_root: project_root(opts),
      platform: Keyword.get(opts, :platform, :all),
      opts: opts
    }
  end

  defp project_root(opts) do
    case Keyword.get(opts, :project_root) do
      root when is_binary(root) and root != "" ->
        Path.expand(root)

      _ ->
        case Application.get_env(:dala, :project_root) do
          root when is_binary(root) and root != "" -> Path.expand(root)
          _ -> File.cwd!()
        end
    end
  end

  defp aggregate_status([]), do: :ok

  defp aggregate_status(results) do
    statuses = Enum.map(results, & &1.status)

    cond do
      :error in statuses -> :error
      :missing in statuses -> :missing
      :ok in statuses -> :ok
      Enum.all?(statuses, &(&1 == :unsupported)) -> :unsupported
      true -> :error
    end
  end

  defp detail_string(value) when is_binary(value), do: value
  defp detail_string(value), do: inspect(value)
end

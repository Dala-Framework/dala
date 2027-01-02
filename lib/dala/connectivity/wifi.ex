defmodule Dala.Connectivity.Wifi do
  @moduledoc """
  WiFi network information and configuration.

  Provides access to WiFi network state, connected network info,
  and (where supported) the ability to scan for nearby networks.

  Requires `:wifi` permission on Android (iOS does not expose WiFi scanning to apps).

  ## Events

  WiFi events arrive as:

      handle_info({:wifi, :state_changed, %{connected: boolean, ssid: ssid, bssid: bssid, ip: ip}}, socket)
      handle_info({:wifi, :scan_result, [%{ssid: ssid, bssid: bssid, rssi: rssi, security: security}]}, socket)

  iOS: `NEHotspotConfigurationManager` (limited), `CNCopyCurrentNetworkInfo` (deprecated but works).
  Android: `WifiManager`, `ConnectivityManager`.
  """

  @type security_type :: :open | :wep | :wpa | :wpa2 | :wpa3 | :unknown

  @doc """
  Get currently connected WiFi network info.

  Returns:
      %{
        connected: boolean,
        ssid: String.t() | nil,
        bssid: String.t() | nil,
        ip: String.t() | nil,
        rssi: integer | nil
      }
  """
  @spec current_network() :: map()
  @spec current_network(module()) :: map()
  def current_network(native \\ default_native()) do
    case native.wifi_current_network() do
      %{connected: connected} = info ->
        %{
          connected: !!connected,
          ssid: Map.get(info, :ssid),
          bssid: Map.get(info, :bssid),
          ip: Map.get(info, :ip),
          rssi: Map.get(info, :rssi)
        }

      _ ->
        %{connected: false, ssid: nil, bssid: nil, ip: nil, rssi: nil}
    end
  end

  @doc """
  Check if device is connected to WiFi.
  """
  @spec connected?() :: boolean()
  @spec connected?(module()) :: boolean()
  def connected?(native \\ default_native()) do
    case current_network(native) do
      %{connected: true} -> true
      _ -> false
    end
  end

  @doc """
  Scan for nearby WiFi networks (Android only).

  Results arrive as `:wifi, :scan_result` message.

  iOS: Not supported by public APIs (will return `{:error, :not_supported}`).
  """
  @spec scan(Dala.Socket.t()) :: Dala.Socket.t()
  @spec scan(Dala.Socket.t(), module()) :: Dala.Socket.t()
  def scan(socket, native \\ default_native()) do
    case native.wifi_start_scan() do
      :ok -> {:ok, socket}
      {:error, reason} -> {:error, reason}
      other -> other
    end
  end

  @doc """
  Get WiFi IP address (convenience wrapper).
  """
  @spec ip_address() :: String.t() | nil
  @spec ip_address(module()) :: String.t() | nil
  def ip_address(native \\ default_native()) do
    case current_network(native) do
      %{ip: ip} when is_binary(ip) -> ip
      _ -> nil
    end
  end

  @doc """
  Enable WiFi (Android only, requires special permissions).

  iOS: Not supported.
  """
  @spec enable() :: :ok | {:error, term()}
  @spec enable(module()) :: :ok | {:error, term()}
  def enable(native \\ default_native()) do
    native.wifi_enable()
  end

  @doc """
  Disable WiFi (Android only, requires special permissions).

  iOS: Not supported.
  """
  @spec disable() :: :ok | {:error, term()}
  @spec disable(module()) :: :ok | {:error, term()}
  def disable(native \\ default_native()) do
    native.wifi_disable()
  end

  defp default_native, do: Application.get_env(:dala, :native_module, Dala.Platform.Native)
end

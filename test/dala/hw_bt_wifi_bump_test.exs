defmodule Dala.HwBtWifiBumpTest do
  use ExUnit.Case, async: false

  defmodule Stub do
    def nfc_available, do: true
    def nfc_start_scan(_msg), do: :ok
    def nfc_stop_scan, do: :ok
    def scanner_scan(_payload), do: :ok
    def bluetooth_state, do: :powered_on
    def bluetooth_start_scan(_services, _timeout), do: :ok
    def bluetooth_stop_scan, do: :ok
    def bluetooth_connect(_id), do: :ok
    def bluetooth_disconnect(_id), do: :ok
    def bluetooth_discover_services(_id), do: []
    def bluetooth_read_characteristic(_id, _s, _c), do: {:ok, <<>>}
    def bluetooth_write_characteristic(_id, _s, _c, _data, _type), do: :ok
    def bluetooth_subscribe(_id, _s, _c), do: :ok
    def bluetooth_unsubscribe(_id, _s, _c), do: :ok
    def wifi_current_network, do: %{connected: true, ip: "1.2.3.4", ssid: "x"}
    def wifi_start_scan, do: :ok
    def wifi_enable, do: :ok
    def wifi_disable, do: :ok
    def haptic(_type), do: :ok
    def biometric_authenticate(_reason), do: :ok
  end

  defmodule WifiOff do
    def wifi_current_network, do: %{connected: false}
  end

  defmodule WifiUnsupportedScan do
    def wifi_start_scan, do: {:error, :unsupported}
  end

  setup do
    prev = Application.get_env(:dala, :native_module)
    Application.put_env(:dala, :native_module, Stub)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala, :native_module, prev),
        else: Application.delete_env(:dala, :native_module)
    end)

    :ok
  end

  test "hardware bump coverage" do
    socket = %{}
    # env default path
    assert Dala.Hardware.NFC.available?() == true
    assert Dala.Hardware.NFC.start_scan(socket) == socket
    assert Dala.Hardware.NFC.start_scan(socket, message: "m") == socket
    assert Dala.Hardware.NFC.stop_scan(socket) == socket
    # explicit path
    assert Dala.Hardware.NFC.available?(Stub) == true
    assert Dala.Hardware.NFC.start_scan(socket, [], Stub) == socket
    assert Dala.Hardware.NFC.stop_scan(socket, Stub) == socket

    assert Dala.Hardware.Scanner.scan(socket) == socket
    assert Dala.Hardware.Scanner.scan(socket, formats: [:qr]) == socket
    assert Dala.Hardware.Scanner.scan(socket, [], Stub) == socket

    for t <- [:light, :medium, :heavy, :success, :error, :warning] do
      assert Dala.Hardware.Haptic.trigger(socket, t) == socket
      assert Dala.Hardware.Haptic.trigger(socket, t, Stub) == socket
    end

    assert Dala.Hardware.Biometric.authenticate(socket) == socket
    assert Dala.Hardware.Biometric.authenticate(socket, reason: "x") == socket
    assert Dala.Hardware.Biometric.authenticate(socket, [], Stub) == socket
  end

  test "wifi and bluetooth bump coverage" do
    socket = %{}

    assert Dala.Connectivity.Wifi.current_network()[:connected] == true
    assert Dala.Connectivity.Wifi.connected?() == true
    assert Dala.Connectivity.Wifi.ip_address() == "1.2.3.4"
    assert Dala.Connectivity.Wifi.scan(socket) == {:ok, socket}
    assert Dala.Connectivity.Wifi.scan(socket, WifiUnsupportedScan) == {:error, :unsupported}
    assert Dala.Connectivity.Wifi.enable() == :ok
    assert Dala.Connectivity.Wifi.disable() == :ok
    refute Dala.Connectivity.Wifi.connected?(WifiOff)
    assert Dala.Connectivity.Wifi.ip_address(WifiOff) == nil
    assert Dala.Connectivity.Wifi.current_network(WifiOff) == %{connected: false, ssid: nil, bssid: nil, ip: nil, rssi: nil}

    assert Dala.Hardware.Bluetooth.state() == :powered_on
    assert Dala.Hardware.Bluetooth.start_scan(socket) == socket
    assert Dala.Hardware.Bluetooth.start_scan(socket, services: ["1"], timeout_ms: 1) == socket
    assert Dala.Hardware.Bluetooth.stop_scan(socket) == socket
    assert Dala.Hardware.Bluetooth.connect(socket, "id") == socket
    assert Dala.Hardware.Bluetooth.disconnect(socket, "id") == socket
    assert Dala.Hardware.Bluetooth.discover_services(socket, "id") == socket
    assert Dala.Hardware.Bluetooth.read_characteristic(socket, "id", "s", "c") == socket
    assert Dala.Hardware.Bluetooth.write_characteristic(socket, "id", "s", "c", <<0>>) == socket
    assert Dala.Hardware.Bluetooth.subscribe(socket, "id", "s", "c") == socket
    assert Dala.Hardware.Bluetooth.unsubscribe(socket, "id", "s", "c") == socket
  end
end

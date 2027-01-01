defmodule Dala.PlatformWrappersCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.Test.NativeStub

  setup do
    prev = Application.get_env(:dala, :native_module)
    Application.put_env(:dala, :native_module, NativeStub)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala, :native_module, prev),
        else: Application.delete_env(:dala, :native_module)

      for key <- [
            {NativeStub, :clipboard},
            {NativeStub, :clipboard_get},
            {NativeStub, :shared},
            {NativeStub, :opened_url},
            {NativeStub, :can_open},
            {NativeStub, :initial_url},
            {NativeStub, :watched},
            {NativeStub, :background},
            {NativeStub, :wakelock},
            {NativeStub, :haptic},
            {NativeStub, :biometric_reason},
            {NativeStub, :check_permission},
            {NativeStub, :request_permission},
            {NativeStub, :location},
            {NativeStub, :notify_schedule},
            {NativeStub, :notify_cancel},
            {NativeStub, :notify_push},
            {NativeStub, :nfc_scan},
            {NativeStub, :scanner_scan}
          ] do
        Process.delete(key)
      end
    end)

    :ok
  end

  test "permissions API mappings" do
    assert :camera in Dala.Permissions.supported_permissions()
    assert Dala.Permissions.supported?(:camera)
    refute Dala.Permissions.supported?(:nope)
    assert Dala.Permissions.permission_string(:camera) == "camera"
    assert Dala.Permissions.permission_string(:microphone) == "microphone"
    assert Dala.Permissions.permission_string(:bluetooth) == "bluetooth"
    assert Dala.Permissions.permission_string(:location) == "location"
    assert Dala.Permissions.permission_string(:storage) == "storage"
    assert Dala.Permissions.permission_string(:photos) == "photos"
    assert Dala.Permissions.permission_string(:contacts) == "contacts"
    assert Dala.Permissions.permission_string(:notifications) == "notifications"
    assert Dala.Permissions.permission_string(:nfc) == "nfc"

    assert Dala.Permissions.ios_plist_key(:camera) == "NSCameraUsageDescription"
    assert Dala.Permissions.ios_plist_key(:microphone) == "NSMicrophoneUsageDescription"
    assert Dala.Permissions.ios_plist_key(:bluetooth) == "NSBluetoothAlwaysUsageDescription"
    assert Dala.Permissions.ios_plist_key(:location) == "NSLocationWhenInUseUsageDescription"
    assert Dala.Permissions.ios_plist_key(:photos) == "NSPhotoLibraryUsageDescription"
    assert Dala.Permissions.ios_plist_key(:contacts) == "NSContactsUsageDescription"
  end

  test "permissions API check/request" do
    assert Dala.Permissions.ios_plist_key(:nfc) == "NFCReaderUsageDescription"
    assert Dala.Permissions.ios_plist_key(:storage) == nil

    Process.put({NativeStub, :check_permission}, true)
    assert Dala.Permissions.check(:camera, NativeStub) == :granted
    Process.put({NativeStub, :check_permission}, false)
    assert Dala.Permissions.check(:camera, NativeStub) == :denied
    assert Dala.Permissions.check(:nope, NativeStub) == :denied

    Process.put({NativeStub, :request_permission}, :granted)
    assert Dala.Permissions.request(self(), :camera, NativeStub) == :ok
    assert_receive {:permission_result, :camera, :granted}

    assert Dala.Permissions.request(self(), :nope, NativeStub) ==
             {:error, :unsupported_permission}
  end

  test "wakelock wrapper" do
    assert Dala.Wakelock.enable(NativeStub) == :ok
    assert Dala.Wakelock.enabled?(NativeStub) == true
    assert Dala.Wakelock.disable(NativeStub) == :ok
    refute Dala.Wakelock.enabled?(NativeStub)
    assert Dala.Wakelock.toggle([enable: true], NativeStub) == :ok
    assert Dala.Wakelock.toggle([enable: false], NativeStub) == :ok
  end

  test "clipboard/share/background/linking wrappers" do
    socket = %{}

    assert Dala.Platform.Clipboard.put(socket, "hi", NativeStub) == socket
    Process.put({NativeStub, :clipboard_get}, {:ok, "hi"})
    assert Dala.Platform.Clipboard.get(socket, NativeStub) == {:clipboard, :ok, "hi"}
    Process.put({NativeStub, :clipboard_get}, :empty)
    assert Dala.Platform.Clipboard.get(socket, NativeStub) == {:clipboard, :empty}

    assert Dala.Platform.Share.text(socket, "hello", NativeStub) == socket
    assert Process.get({NativeStub, :shared}) == "hello"

    assert Dala.Platform.Background.acquire([], NativeStub) ==
             {:ok, %{id: 1, mode: :foreground_service}}

    assert Process.get({NativeStub, :background}) ==
             {:acquire, "Dala background task", "", "", self()}

    assert Dala.Platform.Background.release(1, NativeStub) == :ok
    assert Process.get({NativeStub, :background}) == {:release, 1}

    assert Dala.Platform.Linking.open_url(socket, "https://x.test", NativeStub) == socket
    assert Dala.Platform.Linking.can_open?("https://x.test", NativeStub) == true
    Process.put({NativeStub, :can_open}, false)
    refute Dala.Platform.Linking.can_open?("https://no.test", NativeStub)
    Process.put({NativeStub, :initial_url}, nil)
    assert Dala.Platform.Linking.initial_url(NativeStub) == nil
    Process.put({NativeStub, :initial_url}, "myapp://open")
    assert Dala.Platform.Linking.initial_url(NativeStub) == "myapp://open"
  end

  test "haptic and biometric wrappers" do
    socket = %{}

    for type <- [:light, :medium, :heavy, :success, :error, :warning] do
      assert Dala.Hardware.Haptic.trigger(socket, type, NativeStub) == socket
      assert Process.get({NativeStub, :haptic}) == type
    end

    assert Dala.Hardware.Biometric.authenticate(socket, [reason: "Pay"], NativeStub) == socket
    assert Process.get({NativeStub, :biometric_reason}) == "Pay"
    assert Dala.Hardware.Biometric.authenticate(socket, [], NativeStub) == socket
    assert Process.get({NativeStub, :biometric_reason}) == "Authenticate"
  end

  test "permissions android and validation" do
    assert Dala.Permissions.android_permission(:camera) == "CAMERA"
    assert Dala.Permissions.android_permission(:microphone) == "RECORD_AUDIO"
    assert Dala.Permissions.android_permission(:bluetooth) == "BLUETOOTH_CONNECT"
    assert Dala.Permissions.android_permission(:location) == "ACCESS_FINE_LOCATION"
    assert Dala.Permissions.android_permission(:storage) == "READ_EXTERNAL_STORAGE"
    assert Dala.Permissions.android_permission(:photos) == "READ_MEDIA_IMAGES"
    assert Dala.Permissions.android_permission(:contacts) == "READ_CONTACTS"
    assert Dala.Permissions.android_permission(:notifications) == "POST_NOTIFICATIONS"
    assert Dala.Permissions.android_permission(:nfc) == "NFC"
    assert Dala.Permissions.android_permission(:nope) == nil

    assert Dala.Permissions.validate_permissions([:camera, :nfc]) == :ok

    assert Dala.Permissions.validate_permissions([:camera, :nope]) ==
             {:error, {:unsupported_permissions, [:nope]}}
  end

  test "nfc and scanner wrappers" do
    socket = %{}
    assert Dala.Hardware.NFC.available?(NativeStub) == false
    assert Dala.Hardware.NFC.start_scan(socket, [message: "Scan"], NativeStub) == socket
    assert Dala.Hardware.NFC.start_scan(socket, [], NativeStub) == socket
    assert Dala.Hardware.NFC.stop_scan(socket, NativeStub) == socket

    assert Dala.Hardware.Scanner.scan(socket, [formats: [:qr, :ean13]], NativeStub) == socket
    assert Dala.Hardware.Scanner.scan(socket, [], NativeStub) == socket
    assert Process.get({NativeStub, :scanner_scan}) |> IO.iodata_to_binary() =~ "qr"
  end

  test "location and notify wrappers" do
    socket = %{}
    assert Dala.Platform.Location.get_once(socket, NativeStub) == socket
    assert Process.get({NativeStub, :location}) == :once
    assert Dala.Platform.Location.start(socket, [accuracy: :high], NativeStub) == socket
    assert Process.get({NativeStub, :location}) == {:start, :high}
    assert Dala.Platform.Location.stop(socket, NativeStub) == socket
    assert Process.get({NativeStub, :location}) == :stop

    assert Dala.Platform.Notify.cancel(socket, "id1", NativeStub) == socket
    assert Process.get({NativeStub, :notify_cancel}) == "id1"
    assert Dala.Platform.Notify.register_push(socket, NativeStub) == socket
    assert Process.get({NativeStub, :notify_push}) == true

    assert Dala.Platform.Notify.schedule(socket,
             id: "n1",
             title: "T",
             body: "B",
             delay_seconds: 5,
             data: %{screen: "home"},
             native: NativeStub
           ) == socket

    payload = Process.get({NativeStub, :notify_schedule}) |> IO.iodata_to_binary()
    assert payload =~ "n1"
  end

  test "wifi and bluetooth wrappers" do
    socket = %{}
    assert Dala.Connectivity.Wifi.current_network(NativeStub) == %{connected: true, ssid: "test"}
    assert Dala.Connectivity.Wifi.connected?(NativeStub) == true
    assert Dala.Connectivity.Wifi.scan(socket, NativeStub) == socket
    assert Dala.Connectivity.Wifi.ip_address(NativeStub) == nil
    assert Dala.Connectivity.Wifi.enable(NativeStub) == :ok
    assert Dala.Connectivity.Wifi.disable(NativeStub) == :ok

    # disconnected/empty cases
    defmodule WifiStub2 do
      def wifi_current_network, do: %{connected: false}
      def wifi_start_scan, do: :ok
      def wifi_enable, do: :ok
      def wifi_disable, do: :ok
    end

    refute Dala.Connectivity.Wifi.connected?(WifiStub2)
    assert Dala.Connectivity.Wifi.ip_address(WifiStub2) == nil

    assert Dala.Hardware.Bluetooth.state(NativeStub) == :powered_on

    assert Dala.Hardware.Bluetooth.start_scan(socket, [services: [], timeout_ms: 100], NativeStub) ==
             socket

    assert Dala.Hardware.Bluetooth.stop_scan(socket, NativeStub) == socket
    assert Dala.Hardware.Bluetooth.connect(socket, "dev1", NativeStub) == socket
    assert Dala.Hardware.Bluetooth.disconnect(socket, "dev1", NativeStub) == socket
    assert Dala.Hardware.Bluetooth.discover_services(socket, "dev1", NativeStub) == socket

    assert Dala.Hardware.Bluetooth.read_characteristic(socket, "dev1", "svc", "char", NativeStub) ==
             socket

    assert Dala.Hardware.Bluetooth.write_characteristic(
             socket,
             "dev1",
             "svc",
             "char",
             <<1>>,
             NativeStub
           ) == socket

    assert Dala.Hardware.Bluetooth.subscribe(socket, "dev1", "svc", "char", NativeStub) == socket

    assert Dala.Hardware.Bluetooth.unsubscribe(socket, "dev1", "svc", "char", NativeStub) ==
             socket
  end

  test "wifi and bluetooth extra branches" do
    socket = %{}

    defmodule WifiStub2 do
      def wifi_current_network, do: %{connected: false}
      def wifi_start_scan, do: :ok
      def wifi_enable, do: :ok
      def wifi_disable, do: :ok
    end

    refute Dala.Connectivity.Wifi.connected?(WifiStub2)
    assert Dala.Connectivity.Wifi.ip_address(WifiStub2) == nil

    defmodule WifiStub3 do
      def wifi_current_network, do: %{connected: true, ip: "1.2.3.4"}
      def wifi_start_scan, do: :ok
      def wifi_enable, do: :ok
      def wifi_disable, do: :ok
    end

    assert Dala.Connectivity.Wifi.connected?(WifiStub3) == true
    assert Dala.Connectivity.Wifi.ip_address(WifiStub3) == "1.2.3.4"
    assert Dala.Connectivity.Wifi.scan(socket, WifiStub3) == socket

    assert Dala.Hardware.Bluetooth.start_scan(socket, [], Dala.Test.NativeStub) == socket
  end
end

defmodule Dala.Message.IngressTest do
  use ExUnit.Case, async: true

  alias Dala.Message
  alias Dala.Message.Ingress
  alias Dala.Message.Source

  test "normalizes device lifecycle events" do
    assert {:ok, %Message{} = msg} = Ingress.classify({:dala_device, :did_enter_background})

    assert msg.kind == :device
    assert %Source{kind: :device, id: :device} = msg.source
    assert msg.channel == {:device, :lifecycle}
    assert msg.event == :did_enter_background
    assert msg.payload == nil

    assert {:ok, msg} = Ingress.classify({:dala_device, :battery_level_changed, 42})
    assert msg.event == :battery_level_changed
    assert msg.payload == 42
  end

  test "normalizes platform-specific iOS and Android events" do
    assert {:ok, msg} = Ingress.classify({:dala_device_ios, :protected_data_did_become_available})
    assert msg.kind == :device
    assert msg.channel == {:device, :ios}
    assert %Source{kind: :native, id: :ios} = msg.source

    assert {:ok, msg} = Ingress.classify({:dala_device_android, :doze_mode_changed, true})
    assert msg.channel == {:device, :android}
    assert msg.event == :doze_mode_changed
    assert msg.payload == true
  end

  test "normalizes platform API results across subsystems" do
    cases = [
      {{:camera, :photo, %{path: "/tmp/p.jpg"}}, :camera, :photo, %{path: "/tmp/p.jpg"}},
      {{:camera, :cancelled}, :camera, :cancelled, nil},
      {{:photos, :picked, [%{path: "/tmp/a.jpg"}]}, :photos, :picked, [%{path: "/tmp/a.jpg"}]},
      {{:files, :cancelled}, :files, :cancelled, nil},
      {{:audio, :recorded, %{path: "/tmp/a.aac"}}, :audio, :recorded, %{path: "/tmp/a.aac"}},
      {{:storage, :saved_to_library, "/tmp/a.jpg"}, :storage, :saved_to_library, "/tmp/a.jpg"},
      {{:storage, :error, :save_to_library, :denied}, :storage, :error,
       %{operation: :save_to_library, reason: :denied}},
      {{:scan, :result, %{type: :qr, value: "x"}}, :scan, :result, %{type: :qr, value: "x"}},
      {{:permission, :camera, :granted}, :permissions, :camera, :granted},
      {{:permission_result, :camera, :denied}, :permissions, :camera, :denied},
      {{:location, %{lat: 1.0, lon: 2.0}}, :location, :update, %{lat: 1.0, lon: 2.0}},
      {{:location, :error, :denied}, :location, :error, :denied},
      {{:motion, %{ax: 0.1}}, :motion, :update, %{ax: 0.1}},
      {{:biometric, :success}, :biometric, :success, nil},
      {{:nfc, :tag, %{tech: "Ndef", raw: "https://example.com"}}, :nfc, :tag,
       %{tech: "Ndef", raw: "https://example.com", parsed: Dala.Ui.Scan.parse("https://example.com")}},
      {{:webview, :message, %{"event" => "tap"}}, :webview, :message, %{"event" => "tap"}},
      {{:alert, :confirmed_delete}, :alert, :confirmed_delete, nil},
      {{:notification, %{id: "n1"}}, :notifications, :received, %{id: "n1"}},
      {{:push_token, :ios, "abc"}, :notifications, :push_token, %{platform: :ios, token: "abc"}},
      {{:settings, :changed, {"theme", "dark"}}, :settings, :changed, {"theme", "dark"}},
      {{:linking, :url, "https://example.com"}, :linking, :url, "https://example.com"},
      {{:bluetooth, :state_changed, :powered_on}, :bluetooth, :state_changed, :powered_on},
      {{:bluetooth, :operation_error, %{id: "dev", operation: "read", error: "timeout"}}, :bluetooth,
       :operation_error, %{id: "dev", operation: "read", error: "timeout"}},
      {{:wifi, :state_changed, %{connected: true}}, :wifi, :state_changed, %{connected: true}},
      {{:wifi, :scan_error, %{error: "unsupported"}}, :wifi, :scan_error, %{error: "unsupported"}},
      {{:clipboard, :ok, "text"}, :clipboard, :ok, "text"},
      {{:clipboard, :empty}, :clipboard, :empty, nil}
    ]

    for {legacy, subsystem, event, payload} <- cases do
      assert {:ok, %Message{} = msg} = Ingress.classify(legacy)
      assert msg.kind == :platform
      assert msg.channel == {:platform, subsystem}
      assert msg.event == event
      assert msg.payload == payload
      assert %Source{kind: :native, id: ^subsystem} = msg.source
    end
  end

  test "normalizes JSON wrapper messages with safe existing-atom decoding" do
    json = ~s([{"path":"/tmp/photo.jpg","width":100}])
    legacy = {:dala_file_result, "camera", "photo", json}

    assert {:ok, {:camera, :photo, %{path: "/tmp/photo.jpg", width: 100}}, %Message{} = msg} =
             Ingress.normalize(legacy)

    assert msg.channel == {:platform, :camera}
    assert msg.event == :photo
    assert msg.payload == %{path: "/tmp/photo.jpg", width: 100}

    notif_json = ~s({"id":"n1","title":"Hi","body":"There","data":{"k":"v"},"source":"push"})

    assert {:ok, {:notification, notif}, %Message{} = msg} =
             Ingress.normalize({:dala_launch_notification, notif_json})

    assert notif.source == :push
    assert notif.title == "Hi"
    assert msg.channel == {:platform, :notifications}
    assert msg.payload == notif
  end

  test "malformed JSON and unknown shapes pass through safely without creating atoms" do
    bad_key = "dala_ingress_unknown_key_#{System.unique_integer([:positive])}"
    bad_json = ~s([{"#{bad_key}":"value"}])

    assert {:ok, {:camera, :photo, item}, %Message{} = msg} =
             Ingress.normalize({:dala_file_result, "camera", "photo", bad_json})

    assert Map.has_key?(item, :unknown)
    assert msg.payload == item
    assert_raise ArgumentError, fn -> String.to_existing_atom(bad_key) end

    assert :passthrough == Ingress.classify({:unknown_subsystem, :event, :payload})
    assert :passthrough == Ingress.classify({:not_a_message, :tuple})
    assert :passthrough == Ingress.classify("plain string")

    assert :passthrough ==
             Ingress.classify(
               {:dala_event, %Dala.Event.Address{screen: __MODULE__, widget: :button, id: :x},
                :tap, nil}
             )

    assert {:notification, %{source: :local, data: %{}}} =
             Ingress.legacy_message({:dala_launch_notification, "{bad json"})

    assert {:camera, :photo, %{}} =
             Ingress.legacy_message({:dala_file_result, :camera, :photo, "not json"})
  end

  test "legacy_message returns original terms for recognized shapes" do
    legacy = {:permission, :camera, :granted}
    assert Ingress.legacy_message(legacy) == legacy
    assert {:unknown, :unknown, []} = Ingress.legacy_message({:dala_file_result, nil, nil, "[]"})
  end

  test "enriches NFC tag events with parsed scan data" do
    legacy = {:nfc, :tag, %{tech: "Ndef", raw: "tel:+1234567890"}}

    assert {:ok, {:nfc, :tag, payload}, %Message{} = msg} = Ingress.normalize(legacy)
    assert payload.tech == "Ndef"
    assert payload.raw == "tel:+1234567890"
    assert payload.parsed.type == :phone
    assert payload.parsed.value == %{number: "+1234567890"}
    assert msg.channel == {:platform, :nfc}
    assert msg.event == :tag
  end

  test "normalizes native service error events" do
    assert {:ok, msg} = Ingress.classify({:nfc, :error, %{reason: "cancelled"}})
    assert msg.channel == {:platform, :nfc}
    assert msg.event == :error
    assert msg.payload == %{reason: "cancelled"}

    assert {:ok, msg} = Ingress.classify({:wifi, :scan_error, %{error: "unsupported"}})
    assert msg.channel == {:platform, :wifi}
    assert msg.event == :scan_error
  end

  test "unknown or malformed messages pass through safely" do
    assert :passthrough = Ingress.classify({:unknown_subsystem, :wat, %{}})
    assert :passthrough = Ingress.classify("nope")
    assert :passthrough = Ingress.normalize({:mystery, 1, 2, 3})
  end
end

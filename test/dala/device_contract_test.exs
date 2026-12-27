defmodule Dala.DeviceContractTest do
  use ExUnit.Case, async: false

  alias Dala.Device.{Android, Device, Ios}
  alias Dala.Message

  setup do
    start_supervised!({Dala.Device.Ios, []})
    start_supervised!({Dala.Device.Android, []})
    start_supervised!({Dala.Device.Device, []})
    :ok
  end

  defp eventually(fun, attempts \\ 50)

  defp eventually(_fun, 0), do: flunk("condition never became true")

  defp eventually(fun, attempts) do
    if fun.() do
      :ok
    else
      Process.sleep(10)
      eventually(fun, attempts - 1)
    end
  end

  test "cross-platform device fan-out keeps legacy raw delivery by default" do
    assert :ok = Device.subscribe([:app])
    send(Device, {:dala_device, :did_enter_background})

    assert_receive {:dala_device, :did_enter_background}, 500
    refute_receive {:dala_message, _}, 50
    assert :ok = Device.unsubscribe()
  end

  test "cross-platform device fan-out supports opt-in envelope delivery" do
    assert :ok = Device.subscribe(:all, delivery: :envelope)
    send(Device, {:dala_device, :battery_level_changed, 77})

    assert_receive {:dala_message, %Message{} = msg}, 500
    assert msg.kind == :device
    assert msg.channel == {:device, :lifecycle}
    assert msg.event == :battery_level_changed
    assert msg.payload == 77
    refute_receive {:dala_device, _, _}, 50
    assert :ok = Device.unsubscribe()
  end

  test "device subscribe validates delivery and accepts keyword options" do
    assert :ok = Device.subscribe(delivery: :envelope)
    send(Device, {:dala_device, :screen_off})
    assert_receive {:dala_message, %Message{event: :screen_off}}, 500
    assert :ok = Device.unsubscribe()

    assert {:error, {:invalid_delivery, :bogus}} = Device.subscribe(:all, delivery: :bogus)
  end

  test "iOS fan-out supports legacy raw and opt-in envelope delivery" do
    assert :ok = Ios.subscribe()
    send(Ios, {:dala_device_ios, :protected_data_did_become_available})
    assert_receive {:dala_device_ios, :protected_data_did_become_available}, 500
    refute_receive {:dala_message, _}, 50
    assert :ok = Ios.unsubscribe()

    assert :ok = Ios.subscribe(delivery: :envelope)
    send(Ios, {:dala_device_ios, :protected_data_did_become_available})
    assert_receive {:dala_message, %Message{} = msg}, 500
    assert msg.channel == {:device, :ios}
    assert msg.event == :protected_data_did_become_available
    assert :ok = Ios.unsubscribe()
  end

  test "Android fan-out supports opt-in envelope delivery" do
    assert :ok = Android.subscribe(delivery: :envelope)
    send(Android, {:dala_device_android, :doze_mode_changed, true})

    assert_receive {:dala_message, %Message{} = msg}, 500
    assert msg.channel == {:device, :android}
    assert msg.event == :doze_mode_changed
    assert msg.payload == true
    refute_receive {:dala_device_android, _, _}, 50
    assert :ok = Android.unsubscribe()
  end

  test "dead device subscribers are removed" do
    parent = self()

    pid =
      spawn(fn ->
        :ok = Device.subscribe(:all, delivery: :envelope)
        send(parent, :subscribed)

        receive do
          :stop -> :ok
        end
      end)

    assert_receive :subscribed, 500
    send(pid, :stop)

    eventually(fn ->
      subscribers = GenServer.call(Device, :__test_subscribers__)
      not Map.has_key?(subscribers, pid)
    end)

    send(Device, {:dala_device, :did_become_active})
    refute_receive {:dala_message, _}, 50
  end
end

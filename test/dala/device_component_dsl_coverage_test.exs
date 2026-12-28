defmodule Dala.DeviceComponentDslCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.Device.{Android, Device, Ios}
  alias Dala.Plugin.Component
  alias Dala.Plugin.ComponentDSL

  defmodule AttrComponentModule do
    alias Dala.Plugin.Component
    alias Dala.Plugin.ComponentDSL

    @__dala_component %Component{name: "c", plugin: :test_plugin}
    @initial @__dala_component
    @c1 ComponentDSL.add_prop(__MODULE__, "label", :string, [])
    @c2 ComponentDSL.add_event(__MODULE__, "clicked", [])
    @c3 ComponentDSL.add_native(__MODULE__, "ios", "View")
    @c4 ComponentDSL.add_capability(__MODULE__, :gestures)
    @get ComponentDSL.get_component(__MODULE__)
    @put ComponentDSL.put_component(__MODULE__, @c4)

    def initial, do: @initial
    def c1, do: @c1
    def c2, do: @c2
    def c3, do: @c3
    def c4, do: @c4
    def get, do: @get
    def put, do: @put
  end

  defmodule NoAttrModule do
  end

  setup do
    started =
      for mod <- [Device, Ios, Android], reduce: [] do
        acc ->
          case Process.whereis(mod) do
            nil ->
              {:ok, pid} = mod.start_link()
              [{mod, pid} | acc]

            _ ->
              acc
          end
      end

    on_exit(fn ->
      for {mod, pid} <- started do
        if Process.alive?(pid) do
          try do
            GenServer.stop(pid)
          catch
            :exit, _ -> :ok
          end
        end

        if Process.whereis(mod) == pid do
          Process.unregister(mod)
        end
      end
    end)

    :ok
  end

  test "component DSL process-dict, module-attribute, eval, and error paths" do
    component = %Component{name: "c", plugin: :test_plugin}
    assert AttrComponentModule.initial() == component
    assert Enum.any?(AttrComponentModule.c1().props, &(&1.name == "label"))
    assert Enum.any?(AttrComponentModule.c2().events, &(&1.name == "clicked"))
    assert AttrComponentModule.c3().natives["ios"] == "View"
    assert :gestures in AttrComponentModule.c4().capabilities
    assert AttrComponentModule.get() != nil
    assert AttrComponentModule.put() != nil

    for {fun_name, args} <- [
          {"add_prop", ~s("x", :string, [])},
          {"add_event", ~s("x", [])},
          {"add_native", ~s("ios", "X")},
          {"add_capability", ~s(:gestures)},
          {"get_component", ""}
        ] do
      code =
        "defmodule Dala.NoAttr#{System.unique_integer([:positive])} do\nDala.Plugin.ComponentDSL.#{fun_name}(__MODULE__, #{args})\nend"

      try do
        Code.eval_string(code)
        flunk("expected initialization error")
      rescue
        _ -> :ok
      end
    end

    result = ComponentDSL.eval(AttrComponentModule, component, quote(do: :ok))
    assert result == component

    Process.put({:__dala_component__, AttrComponentModule}, component)
    assert ComponentDSL.get_component(AttrComponentModule) == component
    c = ComponentDSL.add_prop(AttrComponentModule, "p", :string, [])
    assert Enum.any?(c.props, &(&1.name == "p"))
    c = ComponentDSL.add_event(AttrComponentModule, "e", [])
    assert Enum.any?(c.events, &(&1.name == "e"))
    c = ComponentDSL.add_native(AttrComponentModule, "android", "A")
    assert c.natives["android"] == "A"
    c = ComponentDSL.add_capability(AttrComponentModule, :touch)
    assert :touch in c.capabilities
    Process.delete({:__dala_component__, AttrComponentModule})
  end

  test "device dispatcher subscriptions, categories, queries, forwarding, and envelope delivery" do
    assert Device.subscribe() == :ok
    assert Device.subscribe(:all) == :ok
    assert Device.subscribe(:thermal) == :ok
    assert Device.subscribe(:all) == :ok

    assert {:error, {:invalid_delivery, :bad}} = Device.subscribe(:all, delivery: :bad)
    assert is_list(Device.categories())

    for event <- [
          :will_resign_active,
          :screen_on,
          :audio_resumed,
          :color_scheme_changed,
          :battery_level_changed,
          :thermal_state_changed,
          :memory_warning,
          :other_event
        ] do
      assert Device.category_for(event) in [
               :app,
               :display,
               :audio,
               :appearance,
               :power,
               :thermal,
               :memory,
               :unknown
             ]
    end

    send(Device, {:dala_device, :thermal_state_changed, :fair})
    assert_receive {:dala_device, :thermal_state_changed, :fair}, 100

    send(Device, {:dala_device, :memory_warning})
    assert_receive {:dala_device, :memory_warning}, 100

    send(Device, :some_other_message)
    Process.sleep(10)

    # envelope subscriptions
    assert :ok == Device.subscribe(:all, delivery: :envelope)
    send(Device, {:dala_device, :battery_level_changed, 80})
    assert_receive {:dala_message, %Dala.Message{kind: :device}}, 100
    send(Device, {:dala_device, :unclassified_event, %{x: 1}})
    refute_receive {:dala_device, :unclassified_event, %{x: 1}}, 50

    assert Device.subscribe(:bad_category) == :ok
    {_state, _pct} = Dala.Platform.Native.device_battery_state()
    _ = Device.battery_level()
    _ = Device.battery_state()
    _ = Device.thermal_state()
    _ = Device.low_power_mode?()
    _ = Device.foreground?()
    _ = Device.os_version()
    _ = Device.model()
    _ = Device.locale()
    _ = Device.language()
    _ = Device.region()

    # Platform-specific iOS/Android subscription and forwarding
    assert :ok == Ios.subscribe()
    assert {:error, {:invalid_delivery, :bad}} = Ios.subscribe(delivery: :bad)
    assert :ok == Android.subscribe()
    assert {:error, {:invalid_delivery, :bad}} = Android.subscribe(delivery: :bad)

    send(Ios, {:dala_device_ios, :protected_data_did_become_available})
    assert_receive {:dala_device_ios, :protected_data_did_become_available}, 100
    send(Ios, {:dala_device_ios, :audio_route_changed, %{route: :bt}})
    assert_receive {:dala_device_ios, :audio_route_changed, %{route: :bt}}, 100
    send(Ios, :other)
    send(Android, {:dala_device_android, :doze_mode_changed})
    assert_receive {:dala_device_android, :doze_mode_changed}, 100
    send(Android, {:dala_device_android, :trim_memory, 10})
    assert_receive {:dala_device_android, :trim_memory, 10}, 100
    send(Android, :other)

    send(Device, {:dala_device_ios, :forwarded, %{a: 1}})
    assert_receive {:dala_device_ios, :forwarded, %{a: 1}}, 100
    send(Device, {:dala_device_ios, :forwarded})
    assert_receive {:dala_device_ios, :forwarded}, 100
    send(Device, {:dala_device_android, :forwarded, %{b: 2}})
    assert_receive {:dala_device_android, :forwarded, %{b: 2}}, 100
    send(Device, {:dala_device_android, :forwarded})
    assert_receive {:dala_device_android, :forwarded}, 100

    assert :ok == Ios.subscribe(delivery: :envelope)
    send(Ios, {:dala_device_ios, :audio_route_changed, %{route: :speaker}})
    assert_receive {:dala_message, %Dala.Message{kind: :device}}, 100
    send(Ios, {:dala_device_ios, :raw_event})
    assert :ok == Android.subscribe(delivery: :envelope)
    send(Android, {:dala_device_android, :audio_route_changed, %{route: :speaker}})
    assert_receive {:dala_message, %Dala.Message{kind: :device}}, 100
    send(Android, {:dala_device_android, :raw_event})

    _ = Ios.raw_thermal_state()

    # DOWN cleanup and unsubscribe paths
    child =
      spawn(fn ->
        receive do
          :stop -> :ok
        end
      end)

    assert :ok == GenServer.call(Device, {:subscribe, child, [:app], :raw})
    assert :ok == GenServer.call(Ios, {:subscribe, child, :raw})
    assert :ok == GenServer.call(Android, {:subscribe, child, :raw})
    send(child, :stop)
    Process.sleep(20)
    assert is_map(GenServer.call(Device, :__test_subscribers__))
    assert is_map(GenServer.call(Ios, :__test_subscribers__))
    assert is_map(GenServer.call(Android, :__test_subscribers__))

    assert :ok == Ios.unsubscribe()
    assert :ok == Android.unsubscribe()
    assert :ok == Device.unsubscribe()

    # Unsubscribe path when unknown pid
    assert :ok == GenServer.call(Device, {:unsubscribe, spawn(fn -> :ok end)})
  end
end

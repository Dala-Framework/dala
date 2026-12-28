defmodule Dala.Ui.NativeViewEventTest do
  use ExUnit.Case, async: false

  alias Dala.Ui.NativeView.Server

  defmodule Echo do
    use Dala.Ui.NativeView

    def mount(_props, socket), do: {:ok, Dala.Socket.assign(socket, :last, nil)}
    def render(assigns), do: %{last: assigns.last}

    def handle_event("set", payload, socket) do
      {:noreply, Dala.Socket.assign(socket, :last, payload)}
    end
  end

  setup do
    start_supervised!(Dala.Ui.NativeView.Registry)
    :ok
  end

  defp start_echo do
    {:ok, pid} =
      Server.start(
        module: Echo,
        id: :echo,
        screen_pid: self(),
        props: %{},
        platform: :no_render
      )

    on_exit(fn -> if Process.alive?(pid), do: Process.exit(pid, :kill) end)
    pid
  end

  defp wait_until(fun, tries \\ 50)
  defp wait_until(_fun, 0), do: flunk("condition not met")

  defp wait_until(fun, tries) do
    if fun.() do
      :ok
    else
      Process.sleep(10)
      wait_until(fun, tries - 1)
    end
  end

  test "decodes component event payload JSON into a map without atom creation" do
    pid = start_echo()
    send(pid, {:component_event, "set", "{\"unknown_key_xyz\":1,\"nested\":{\"ok\":true}}"})
    assert_receive {:component_changed, :echo, Echo}, 500
    payload = Server.render_props(pid).last
    assert payload["unknown_key_xyz"] == 1
    assert payload["nested"] == %{"ok" => true}
    assert_raise ArgumentError, fn -> String.to_existing_atom("unknown_key_xyz") end
  end

  test "malformed payload and unknown events are dropped safely" do
    pid = start_echo()
    send(pid, {:component_event, "set", "{not json"})
    refute_receive {:component_changed, :echo, Echo}, 100
    assert Process.alive?(pid)
    assert Server.render_props(pid).last == nil

    send(pid, {:component_event, "never_defined", "{}"})
    Process.sleep(30)
    assert Process.alive?(pid)
    assert Server.render_props(pid).last == nil

    send(pid, {:component_event, "set", "{\"value\":2}"})
    assert_receive {:component_changed, :echo, Echo}, 500
    wait_until(fn -> Server.render_props(pid).last == %{"value" => 2} end)
  end

  test "events after unmount are dropped without crashing" do
    pid = start_echo()
    ref = Process.monitor(pid)
    :ok = GenServer.stop(pid, :normal)
    assert_receive {:DOWN, ^ref, :process, _, _}, 500

    send(pid, {:component_event, "set", "{}"})
    refute Process.alive?(pid)
  end
end

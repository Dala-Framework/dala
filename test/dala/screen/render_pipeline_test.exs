defmodule Dala.Screen.RenderPipelineTest do
  use ExUnit.Case, async: false

  alias Dala.Ui.Renderer.Decoder

  defmodule MockRenderNIF do
    use Agent

    def start_link do
      Agent.start_link(fn -> %{calls: [], tap_next: 0} end, name: __MODULE__)
    end

    def calls, do: Agent.get(__MODULE__, & &1.calls)

    def clear_taps,
      do: Agent.update(__MODULE__, fn s -> %{s | calls: [{:clear_taps, []} | s.calls]} end)

    def set_transition(t),
      do: Agent.update(__MODULE__, fn s -> %{s | calls: [{:set_transition, [t]} | s.calls]} end)

    def set_root_binary(b),
      do:
        Agent.update(__MODULE__, fn s ->
          %{s | calls: [{:set_root_binary, [b]} | s.calls]}
        end)

    def apply_patches(b),
      do:
        Agent.update(__MODULE__, fn s ->
          %{s | calls: [{:apply_patches, [b]} | s.calls]}
        end)

    def register_tap(target) do
      Agent.get_and_update(__MODULE__, fn s ->
        {s.tap_next,
         %{s | calls: [{:register_tap, [target]} | s.calls], tap_next: s.tap_next + 1}}
      end)
    end

    def take_launch_notification, do: :none
  end

  defmodule DemoScreen do
    use Dala.Screen, event_delivery: :legacy

    def mount(_params, _session, socket) do
      {:ok, Dala.Socket.assign(socket, :count, 0)}
    end

    def render(assigns) do
      %{
        type: :column,
        props: %{},
        children: [
          %{type: :text, id: "count", props: %{text: "Count: #{assigns.count}"}, children: []}
        ]
      }
    end

    def handle_event("inc", _params, socket) do
      {:noreply, Dala.Socket.assign(socket, :count, socket.assigns.count + 1)}
    end
  end

  setup do
    start_supervised!(Dala.Screen.Manager)
    start_supervised!(Dala.Ui.NativeView.Registry)
    {:ok, _} = MockRenderNIF.start_link()
    :ok
  end

  test "first frame sends full tree and subsequent frames send patches" do
    {:ok, pid} =
      Dala.Screen.start_root(DemoScreen, %{},
        platform: :android,
        nif: MockRenderNIF
      )

    on_exit(fn ->
      try do
        GenServer.stop(pid)
      catch
        :exit, _ -> :ok
      end

      try do
        Process.unregister(:dala_screen)
      rescue
        ArgumentError -> :ok
      end
    end)

    calls_after_first = MockRenderNIF.calls()
    assert Enum.any?(calls_after_first, fn {f, _} -> f == :set_root_binary end)
    refute Enum.any?(calls_after_first, fn {f, _} -> f == :apply_patches end)

    {:set_root_binary, [full_tree_binary]} =
      Enum.find(calls_after_first, fn {f, _} -> f == :set_root_binary end)

    assert {:ok, tree_state} = Decoder.decode_tree(full_tree_binary)
    assert map_size(tree_state.nodes) == 2

    Dala.Screen.dispatch(pid, "inc", %{})

    calls_after_update = MockRenderNIF.calls()
    assert Enum.any?(calls_after_update, fn {f, _} -> f == :apply_patches end)

    [{:apply_patches, [patch_binary]}] =
      Enum.filter(calls_after_update, fn {f, _} -> f == :apply_patches end)

    assert {:ok, [op]} = Decoder.decode_frame(patch_binary)
    assert op.op == :update
    assert op.props.text == "Count: 1"

    # The first set_root_binary call happened only once; updates use patches.
    root_calls = Enum.count(calls_after_update, fn {f, _} -> f == :set_root_binary end)
    assert root_calls == 1
  end
end

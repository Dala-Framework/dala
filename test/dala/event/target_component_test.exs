defmodule Dala.Event.TargetComponentTest do
  use ExUnit.Case, async: false

  alias Dala.Event.Target
  alias Dala.Ui.EventRegistry

  defmodule DummyComponent do
    use Dala.Ui.NativeView

    def mount(_props, socket), do: {:ok, socket}
    def render(_assigns), do: %{}
  end

  setup do
    start_supervised!(Dala.Ui.NativeView.Registry)
    :ok
  end

  defp scope(opts \\ []) do
    %{
      screen_pid: Keyword.get(opts, :screen_pid, self()),
      component_chain: Keyword.get(opts, :component_chain, [])
    }
  end

  defp live_pid do
    spawn(fn -> Process.sleep(:infinity) end)
  end

  describe "resolve({:component, id}, scope) registry fallback" do
    test "resolves an active component by screen and id when not in ancestors" do
      component = live_pid()
      on_exit(fn -> if Process.alive?(component), do: Process.exit(component, :kill) end)
      :ok = Dala.ComponentRegistry.register(self(), :remote_chart, DummyComponent, component)

      assert Target.resolve({:component, :remote_chart}, scope()) == {:ok, component}
    end

    test "ancestor-chain lookup still wins over the registry" do
      ancestor = live_pid()
      registered = live_pid()

      on_exit(fn ->
        for pid <- [ancestor, registered], Process.alive?(pid), do: Process.exit(pid, :kill)
      end)

      :ok = Dala.ComponentRegistry.register(self(), :shared_id, DummyComponent, registered)

      assert Target.resolve(
               {:component, :shared_id},
               scope(component_chain: [{:shared_id, ancestor}])
             ) == {:ok, ancestor}
    end

    test "missing and dead components return component_not_found" do
      assert Target.resolve({:component, :missing}, scope()) ==
               {:error, {:component_not_found, :missing}}

      dead = spawn(fn -> :ok end)
      ref = Process.monitor(dead)
      assert_receive {:DOWN, ^ref, :process, ^dead, _}, 500
      :ok = Dala.ComponentRegistry.register(self(), :dead_remote, DummyComponent, dead)

      assert Target.resolve({:component, :dead_remote}, scope()) ==
               {:error, {:component_not_found, :dead_remote}}

      assert Target.resolve({:component, :dead_remote}, scope()) ==
               {:error, {:component_not_found, :dead_remote}}
    end

    test "falls back to ancestor error shape when no screen lookup applies" do
      assert Target.resolve({:component, :ghost}, %{component_chain: []}) ==
               {:error, {:component_not_in_ancestors, :ghost}}
    end
  end

  describe "EventRegistry component targets" do
    test "widget target {:component, id} stores the active component pid" do
      component = live_pid()
      on_exit(fn -> if Process.alive?(component), do: Process.exit(component, :kill) end)
      :ok = Dala.ComponentRegistry.register(self(), :chart, DummyComponent, component)

      tree = %{
        type: :button,
        id: "save",
        props: %{text: "Save", on_tap: :save, target: {:component, :chart}},
        children: []
      }

      {prepared, registry, _generation} =
        EventRegistry.prepare_tree(tree, %{screen_pid: self(), screen: MyScreen})

      assert [{:tap, reg_id}] = prepared.events
      assert registry[reg_id].target_pid == component
      refute Map.has_key?(prepared.props, :on_tap)
    end

    test "missing component target skips the binding without crashing" do
      tree = %{
        type: :button,
        id: "save",
        props: %{text: "Save", on_tap: :save, target: {:component, :missing}},
        children: []
      }

      {prepared, registry, _generation} =
        EventRegistry.prepare_tree(tree, %{screen_pid: self(), screen: MyScreen})

      assert prepared.events == []
      assert registry == %{}
    end
  end
end

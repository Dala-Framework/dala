defmodule Dala.Ui.NativeViewTest do
  use ExUnit.Case, async: false

  alias Dala.Ui.NativeView

  defmodule Counter do
    use Dala.Ui.NativeView

    def mount(props, socket) do
      {:ok, Dala.Socket.assign(socket, :count, props[:count] || 0)}
    end

    # NativeView components return their PROP MAP (merged into the node's
    # props alongside :module/:id/:component_handle) — not a node map.
    def render(assigns) do
      %{text: "count: #{assigns.count}"}
    end

    def handle_event("inc", _payload, socket),
      do: {:noreply, Dala.Socket.assign(socket, :count, socket.assigns.count + 1)}

    def handle_info({:add, n}, socket),
      do: {:noreply, Dala.Socket.assign(socket, :count, socket.assigns.count + n)}
  end

  setup do
    NativeView.init_module_name_cache()
    start_supervised!(Dala.Ui.NativeView.Registry)
    :ok
  end

  defp text_node(text), do: %{type: :text, props: %{text: text}, children: []}

  defp start_counter(id) do
    node = %{type: :native_view, props: %{module: Counter, id: id}, children: []}
    {expanded, active} = NativeView.expand(node, self(), :no_render)
    pid = Dala.Ui.NativeView.Registry.lookup(self(), id, Counter) |> elem(1)
    {expanded, active, pid}
  end

  describe "expand/3" do
    test "passes a plain tree through untouched" do
      tree = %{type: :column, props: %{}, children: [text_node("hi")]}
      {expanded, active} = NativeView.expand(tree, self(), :no_render)

      assert expanded == tree
      assert MapSet.size(active) == 0
    end

    test "accepts a list of root nodes (what render/1 returns)" do
      trees = [text_node("a"), text_node("b")]
      {expanded, active} = NativeView.expand(trees, self(), :no_render)

      assert expanded == trees
      assert MapSet.size(active) == 0
    end

    test "expands a native_view node into serialisable form" do
      node = %{
        type: :native_view,
        props: %{module: Counter, id: :counter1, count: 5},
        children: []
      }

      {expanded, active} = NativeView.expand(node, self(), :no_render)

      assert expanded.props.module == "Dala_Ui_NativeViewTest_Counter"
      assert expanded.props.id == "counter1"
      # :no_render platform yields handle 0 — no NIF round-trip in tests
      assert expanded.props.component_handle == 0
      assert expanded.children == []

      assert MapSet.equal?(active, MapSet.new([{:counter1, Counter}]))
    end

    test "renders the component's own assigns" do
      node = %{type: :native_view, props: %{module: Counter, id: :c}, children: []}
      {expanded, _} = NativeView.expand(node, self(), :no_render)

      assert expanded.props.text == "count: 0"
    end

    test "reuses the component process across renders and pushes new props" do
      node = %{type: :native_view, props: %{module: Counter, id: :same}, children: []}

      {first, _} = NativeView.expand(node, self(), :no_render)

      {second, active} =
        NativeView.expand(
          %{node | props: %{module: Counter, id: :same, count: 9}},
          self(),
          :no_render
        )

      assert first.props.component_handle == second.props.component_handle
      assert second.props.text == "count: 9"
      assert MapSet.equal?(active, MapSet.new([{:same, Counter}]))
    end

    test "walks children recursively around native views" do
      tree = %{
        type: :column,
        props: %{},
        children: [
          text_node("before"),
          %{type: :native_view, props: %{module: Counter, id: :nested}, children: []},
          text_node("after")
        ]
      }

      {expanded, active} = NativeView.expand(tree, self(), :no_render)

      assert hd(expanded.children).props.text == "before"
      assert List.last(expanded.children).props.text == "after"
      nested = Enum.at(expanded.children, 1)
      assert nested.props.component_handle == 0
      assert MapSet.to_list(active) == [{:nested, Counter}]
    end

    test "raises when module or id are missing/not atoms" do
      assert_raise ArgumentError, ~r/requires :module and :id as atoms/, fn ->
        NativeView.expand(
          %{type: :native_view, props: %{id: :x}, children: []},
          self(),
          :no_render
        )
      end

      assert_raise ArgumentError, ~r/requires :module and :id as atoms/, fn ->
        NativeView.expand(
          %{type: :native_view, props: %{module: Counter}, children: []},
          self(),
          :no_render
        )
      end
    end
  end

  describe "plugin component expansion" do
    defmodule ChartPlugin do
      use Dala.Plugin

      import Dala.Plugin

      description("test chart")

      component "test_chart" do
        prop("series", :map)
        capability(:gestures)
      end
    end

    setup do
      start_supervised!(Dala.Plugin.Registry)
      Dala.Plugin.Registry.register(ChartPlugin)
      :ok
    end

    test "plugin-registered component types expand like native views" do
      node = %{type: "test_chart", props: %{id: :chart1, series: []}, children: []}
      {expanded, active} = NativeView.expand(node, self(), :no_render)

      assert expanded.props.id == "chart1"
      assert expanded.props.module == "test_chart"
      assert expanded.props.component_handle == 0
      assert MapSet.to_list(active) == [{:chart1, {:plugin_component, "test_chart"}}]
    end

    test "plugin components require an :id prop" do
      assert_raise ArgumentError, ~r/requires :id prop/, fn ->
        NativeView.expand(
          %{type: "test_chart", props: %{}, children: []},
          self(),
          :no_render
        )
      end
    end
  end

  describe "component socket context" do
    defmodule ContextComponent do
      use Dala.Ui.NativeView

      def mount(props, socket) do
        send(
          props[:parent],
          {:mount_context, self(), Dala.Socket.screen_pid(socket),
           Dala.Socket.component_id(socket)}
        )

        {:ok, Dala.Socket.assign(socket, :parent, props[:parent])}
      end

      def render(assigns), do: %{context: assigns[:context]}

      def handle_info(message, socket) do
        send(
          socket.assigns.parent,
          {:handler_context, self(), Dala.Socket.screen_pid(socket),
           Dala.Socket.component_id(socket), message}
        )

        {:noreply, socket}
      end
    end

    test "owner screen pid and component id are available in mount and handlers" do
      screen_pid = spawn(fn -> Process.sleep(:infinity) end)

      on_exit(fn ->
        if Process.alive?(screen_pid), do: Process.exit(screen_pid, :kill)
      end)

      {:ok, pid} =
        Dala.Ui.NativeView.Server.start(
          module: ContextComponent,
          id: :context_component,
          screen_pid: screen_pid,
          props: %{parent: self()},
          platform: :no_render
        )

      on_exit(fn -> if Process.alive?(pid), do: Process.exit(pid, :kill) end)

      assert_receive {:mount_context, ^pid, ^screen_pid, :context_component}, 500

      send(pid, :ping)
      assert_receive {:handler_context, ^pid, ^screen_pid, :context_component, :ping}, 500
    end
  end

  describe "registry lifecycle" do
    test "duplicate ids on the same screen raise" do
      start_counter(:dup)

      # A different pid under the same {screen, id, module} key must raise.
      assert_raise ArgumentError, ~r/duplicate id :dup/, fn ->
        Dala.Ui.NativeView.Registry.register(self(), :dup, Counter, self())
      end
    end

    test "duplicate ids on the same screen across modules raise" do
      {_expanded, _active, _pid} = start_counter(:cross_module_dup)

      error =
        assert_raise ArgumentError, ~r/duplicate id :cross_module_dup/, fn ->
          Dala.Ui.NativeView.Registry.register(
            self(),
            :cross_module_dup,
            ContextComponent,
            self()
          )
        end

      message = Exception.message(error)
      assert message =~ "Counter"
      assert message =~ "ContextComponent"
    end

    test "lookup_by_id resolves across modules and reports missing/dead targets" do
      {_expanded, _active, pid} = start_counter(:lookup_by_id)

      assert {:ok, ^pid} = Dala.Ui.NativeView.Registry.lookup_by_id(self(), :lookup_by_id)
      assert {:error, :not_found} = Dala.Ui.NativeView.Registry.lookup_by_id(self(), :missing_id)

      dead = spawn(fn -> :ok end)
      dead_ref = Process.monitor(dead)
      assert_receive {:DOWN, ^dead_ref, :process, ^dead, _}, 500

      :ok = Dala.Ui.NativeView.Registry.register(self(), :dead_id, ContextComponent, dead)

      assert {:error, :dead_target} =
               Dala.Ui.NativeView.Registry.lookup_by_id(self(), :dead_id)

      assert {:error, :not_found} = Dala.Ui.NativeView.Registry.lookup_by_id(self(), :dead_id)
    end

    test "cleanup_dead removes dead entries only" do
      {_expanded, _active, live_pid} = start_counter(:cleanup_live)

      dead = spawn(fn -> :ok end)
      dead_ref = Process.monitor(dead)
      assert_receive {:DOWN, ^dead_ref, :process, ^dead, _}, 500

      :ok = Dala.Ui.NativeView.Registry.register(self(), :cleanup_dead, Counter, dead)
      :ok = Dala.Ui.NativeView.Registry.cleanup_dead(self(), :cleanup_dead)

      assert {:error, :not_found} =
               Dala.Ui.NativeView.Registry.lookup_by_id(self(), :cleanup_dead)

      assert {:ok, ^live_pid} = Dala.Ui.NativeView.Registry.lookup(self(), :cleanup_live, Counter)
    end

    test "reconcile removes stale dead entries even when their key is active" do
      dead = spawn(fn -> :ok end)
      dead_ref = Process.monitor(dead)
      assert_receive {:DOWN, ^dead_ref, :process, ^dead, _}, 500

      :ok = Dala.Ui.NativeView.Registry.register(self(), :stale_active, Counter, dead)

      :ok =
        Dala.Ui.NativeView.Registry.reconcile(
          self(),
          MapSet.new([{:stale_active, Counter}])
        )

      assert {:error, :not_found} =
               Dala.Ui.NativeView.Registry.lookup(self(), :stale_active, Counter)
    end

    test "registry operations are safe when the ETS table is absent" do
      case Process.whereis(Dala.Ui.NativeView.Registry) do
        pid when is_pid(pid) -> GenServer.stop(pid)
        nil -> :ok
      end

      assert {:error, :not_found} = Dala.Ui.NativeView.Registry.lookup(self(), :x, Counter)
      assert {:error, :not_found} = Dala.Ui.NativeView.Registry.lookup_by_id(self(), :x)
      assert :ok = Dala.Ui.NativeView.Registry.cleanup_dead(self(), :x)
      assert :ok = Dala.Ui.NativeView.Registry.deregister(self(), :x, Counter)
      assert :ok = Dala.Ui.NativeView.Registry.reconcile(self(), MapSet.new())
    end

    test "re-registering the same pid is a no-op" do
      {_expanded, _active, pid} = start_counter(:re_reg)

      assert :ok = Dala.Ui.NativeView.Registry.register(self(), :re_reg, Counter, pid)
      assert {:ok, ^pid} = Dala.Ui.NativeView.Registry.lookup(self(), :re_reg, Counter)
    end

    test "deregister removes the entries" do
      start_counter(:gone)

      :ok = Dala.Ui.NativeView.Registry.deregister(self(), :gone, Counter)
      assert {:error, :not_found} = Dala.Ui.NativeView.Registry.lookup(self(), :gone, Counter)
    end

    test "reconcile stops components that left the tree and keeps active ones" do
      {_e1, _a1, kept_pid} = start_counter(:kept)
      {_e2, _a2, reaped_pid} = start_counter(:reaped)

      # Only :kept is present in this render's active set. Monitor before
      # reconciling — the shutdown exit lands quickly.
      reap_ref = Process.monitor(reaped_pid)
      active_keys = MapSet.new([{:kept, Counter}])

      :ok = Dala.Ui.NativeView.Registry.reconcile(self(), active_keys)

      assert Process.alive?(kept_pid)
      {:ok, still_there} = Dala.Ui.NativeView.Registry.lookup(self(), :kept, Counter)
      assert still_there == kept_pid

      assert_receive {:DOWN, ^reap_ref, :process, _, :shutdown}, 1000
      assert {:error, :not_found} = Dala.Ui.NativeView.Registry.lookup(self(), :reaped, Counter)
    end

    test "graceful component stop deregisters itself" do
      {_expanded, _active, pid} = start_counter(:terminating)

      # GenServer.stop runs terminate/2, which deregisters from the registry.
      ref = Process.monitor(pid)
      :ok = GenServer.stop(pid, :normal)
      assert_receive {:DOWN, ^ref, :process, _, _}, 1000

      assert {:error, :not_found} =
               Dala.Ui.NativeView.Registry.lookup(self(), :terminating, Counter)
    end
  end

  describe "component events and messages" do
    test "dispatch/3 runs handle_event and notifies the screen" do
      {_expanded, _active, pid} = start_counter(:events)

      :ok = NativeView.Server.dispatch(pid, "inc", %{})

      assert_receive {:component_changed, :events, Counter}, 1000
      wait_until(fn -> NativeView.Server.render_props(pid) == %{text: "count: 1"} end)
    end

    test "handle_info messages are forwarded to the component" do
      {_expanded, _active, pid} = start_counter(:info_fwd)

      send(pid, {:add, 5})
      wait_until(fn -> NativeView.Server.render_props(pid) == %{text: "count: 5"} end)
    end

    defp wait_until(fun, tries \\ 50)
    defp wait_until(fun, 0), do: fun.()

    defp wait_until(fun, tries) do
      try do
        fun.()
      rescue
        _ ->
          Process.sleep(10)
          wait_until(fun, tries - 1)
      end
    end
  end
end

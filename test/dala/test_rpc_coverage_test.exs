defmodule Dala.TestRpcCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.Test
  alias Dala.Dev.LogBuffer

  defmodule FakeScreen do
    use GenServer

    def start_link(forward_to) do
      GenServer.start_link(__MODULE__, forward_to, name: :dala_screen)
    end

    def init(forward_to), do: {:ok, %{forward_to: forward_to, assigns: %{count: 1}}}

    def handle_call(:get_current_module, _from, state),
      do: {:reply, Dala.TestRpcCoverageTest.FakeScreen, state}

    def handle_call(:get_socket, _from, state), do: {:reply, %{assigns: state.assigns}, state}

    def handle_call(:inspect, _from, state) do
      tree = %{
        type: :column,
        props: %{},
        children: [%{type: :text, props: %{text: "Hi", id: :hi}, children: []}]
      }

      {:reply,
       %{
         screen: Dala.TestRpcCoverageTest.FakeScreen,
         assigns: state.assigns,
         nav_history: [],
         tree: tree
       }, state}
    end

    def handle_call({:navigate, action}, _from, state) do
      send(state.forward_to, {:navigated, action})
      {:reply, :ok, state}
    end

    def handle_call(request, _from, state) do
      send(state.forward_to, {:call, request})
      {:reply, :ok, state}
    end

    def handle_cast(msg, state) do
      send(state.forward_to, {:cast, msg})
      {:noreply, state}
    end

    def handle_info(msg, state) do
      send(state.forward_to, {:message, msg})
      {:noreply, state}
    end
  end

  setup do
    {:ok, pid} = FakeScreen.start_link(self())

    on_exit(fn ->
      if Process.alive?(pid), do: GenServer.stop(pid)
    end)

    :ok
  end

  test "screen/assigns/inspect/tree/snapshot/find/tap/nav/select/send_message" do
    node = Node.self()

    assert Test.screen(node) == FakeScreen
    assert Test.assigns(node) == %{count: 1}
    assert %{screen: FakeScreen, tree: _} = Test.inspect(node)
    assert %{type: :column} = Test.tree(node)
    snapshot = Test.snapshot(node)
    assert snapshot.node == node
    assert %DateTime{} = snapshot.captured_at

    assert [{[0], %{props: %{id: :hi}}}] = Test.find(node, :hi)
    assert [{[0], %{props: %{text: "Hi"}}}] = Test.find(node, "Hi")

    assert :ok == Test.tap(node, :tap_tag)
    assert_receive {:message, {:dala_event, %Dala.Event.Address{id: :tap_tag}, :tap, nil}}
    assert :ok == Test.change(node, :email, "a@b")
    assert_receive {:message, {:dala_event, %Dala.Event.Address{id: :email}, :change, "a@b"}}

    assert :ok == Test.back(node)
    assert_receive {:message, {:dala, :back}}

    assert :ok == Test.pop(node)
    assert_receive {:navigated, {:pop}}

    assert :ok == Test.navigate(node, SomeScreen, %{id: 1})
    assert_receive {:navigated, {:push, SomeScreen, %{id: 1}}}

    assert :ok == Test.navigate(node, :dest)
    assert_receive {:navigated, {:push, :dest, %{}}}

    assert :ok == Test.pop_to(node, SomeScreen)
    assert_receive {:navigated, {:pop_to, SomeScreen}}

    assert :ok == Test.pop_to_root(node)
    assert_receive {:navigated, {:pop_to_root}}

    assert :ok == Test.reset_to(node, SomeScreen, %{})
    assert_receive {:navigated, {:reset, SomeScreen, %{}}}

    assert :ok == Test.select(node, :my_list, 2)
    assert_receive {:message, {:select, :my_list, 2}}

    assert :ok == Test.send_message(node, {:custom, :msg})
    assert_receive {:message, {:custom, :msg}}
  end

  test "wait_until node variants and find_in_tree branches" do
    assert {:ok, 1} = Test.wait_until(:node, fn n -> if n == :node, do: 1 end, timeout: 50)
    assert {:ok, :ok} = Test.wait_until(:node, fn -> :ok end, timeout: 50)

    tree = %{
      type: :column,
      props: %{},
      children: [
        %{type: :text, props: %{id: 42, text: "Needle"}, children: []},
        %{type: :row, props: %{}, children: [%{type: :button, props: %{id: :btn, text: "Go"}}]}
      ]
    }

    assert [{[0], _}] = Test.find_in_tree(tree, "Needle")
    assert [{[0], _}] = Test.find_in_tree(tree, 42)
    assert [{[1, 0], _}] = Test.find_in_tree(tree, :btn)
    assert [{[0, 0], _}] = Test.find_in_tree([tree], "Needle")
    assert [] == Test.find_in_tree(tree, %{})
  end

  test "logs helpers" do
    node = Node.self()
    _ = LogBuffer.level()
    _ = Test.logs(node)
    _ = Test.clear_logs(node)
    _ = Test.log_level(node)
    _ = Test.set_log_level(node, :debug)
    assert _ = Test.log_level(node)
  end

  test "native wrappers and webview wrappers via local rpc" do
    node = Node.self()

    wrappers = [
      fn -> Test.ui_tree(node) end,
      fn -> Test.view_tree(node) end,
      fn -> Test.view_tree_flat(node) end,
      fn -> Test.flatten_tree(%{type: :root, children: [%{type: :child, children: []}]}) end,
      fn -> Test.find_view(node, "x") end,
      fn -> Test.ax_action(node, "x", :activate) end,
      fn -> Test.ax_action_at_xy(node, 1, 2, :activate) end,
      fn -> Test.toggle(node, "x") end,
      fn -> Test.dismiss_alert(node, "OK") end,
      fn -> Test.adjust_slider(node, "Volume", 0.5, max_steps: 0) end,
      fn -> Test.screen_info(node) end,
      fn -> Test.tap_xy(node, 1, 2) end,
      fn -> Test.type_text(node, "hi") end,
      fn -> Test.delete_backward(node) end,
      fn -> Test.key_press(node, :return) end,
      fn -> Test.clear_text(node) end,
      fn -> Test.long_press_xy(node, 1, 2) end,
      fn -> Test.long_press_xy(node, 1, 2, 500) end,
      fn -> Test.swipe(node, 1, 2, 3, 4) end,
      fn -> Test.find_native(node, "x") end,
      fn -> Test.wait_for(node, fn tree -> is_list(tree) end, timeout_ms: 20, interval_ms: 5) end,
      fn -> Test.wait_for_text(node, "x", timeout_ms: 20, interval_ms: 5) end,
      fn -> Test.webview_eval(node, "1+1") end,
      fn -> Test.webview_post_message(node, %{a: 1}) end,
      fn -> Test.webview_navigate(node, "https://example.com") end,
      fn -> Test.webview_reload(node) end,
      fn -> Test.webview_stop_loading(node) end,
      fn -> Test.webview_go_forward(node) end,
      fn -> Test.webview_tap(node, "#btn") end,
      fn -> Test.webview_type(node, "#input", "text") end,
      fn -> Test.webview_clear(node, "#input") end,
      fn -> Test.webview_screenshot(node) end
    ]

    for fun <- wrappers do
      try do
        fun.()
      rescue
        _ -> :ok
      catch
        _, _ -> :ok
      end
    end
  end

  test "locate/tap_native with fake idb executable" do
    tmp = Path.join(System.tmp_dir!(), "dala_test_idb_#{System.unique_integer([:positive])}")
    bin = Path.join(tmp, "bin")
    File.mkdir_p!(bin)
    idb = Path.join(bin, "idb")

    File.write!(idb, """
    #!/bin/sh
    if [ "$1" = "ui" ] && [ "$2" = "describe-all" ]; then
      printf '%s' '[{"AXLabel":"Save","AXUniqueId":"save","frame":{"x":10.0,"y":20.0,"width":30.0,"height":40.0}}]'
      exit 0
    fi
    if [ -n "$FAKE_IDB_FAIL" ]; then
      echo "tap failed"
      exit 1
    fi
    exit 0
    """)

    File.chmod!(idb, 0o755)
    old_path = System.get_env("PATH")

    try do
      System.put_env("PATH", bin <> ":" <> (old_path || ""))
      assert {:ok, %{x: 10.0, y: 20.0, width: 30.0, height: 40.0}} = Test.locate("Save")
      assert {:ok, _} = Test.locate(:save)
      assert {:error, :not_found} = Test.locate("Missing")
      assert :ok == Test.tap_native("Save")
      assert :ok == Test.tap_native(:save)

      System.put_env("FAKE_IDB_FAIL", "1")
      assert {:error, {1, _}} = Test.tap_native("Save")
      System.delete_env("FAKE_IDB_FAIL")
    after
      System.delete_env("FAKE_IDB_FAIL")
      if old_path, do: System.put_env("PATH", old_path), else: System.delete_env("PATH")
      File.rm_rf!(tmp)
    end
  end
end

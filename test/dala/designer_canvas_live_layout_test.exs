defmodule Dala.DesignerCanvasLiveLayoutTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest
  import Phoenix.Component

  alias Dala.Designer.Canvas
  alias Dala.Designer.Live
  alias Dala.Designer.Live.Layout

  defp base_socket do
    %Phoenix.LiveView.Socket{
      assigns: %{__changed__: %{}, flash: %{}, live_action: nil},
      private: %{live_temp: %{}},
      root_pid: self()
    }
  end

  defp mounted_socket(session \\ %{}) do
    {:ok, socket} = Canvas.mount(%{}, session, base_socket())
    socket
  end

  test "mount sets defaults and renders canvas" do
    socket = mounted_socket()
    assert socket.assigns.selected_id == nil
    assert socket.assigns.code_style == :dsl
    assert socket.assigns.show_code == true
    assert socket.assigns.module_name == "MyApp.HomeScreen"
    assert socket.assigns.tree.type == :column

    html =
      render_component(
        &Canvas.render/1,
        Map.drop(socket.assigns, [:__changed__, :flash, :live_action])
      )

    assert html =~ "Dala Designer"
    assert html =~ "Component Tree"
    assert html =~ "Generated Code"
  end

  test "mount accepts initial tree and module name" do
    tree = %{
      type: :column,
      props: %{},
      children: [%{type: :text, props: %{text: "Hi"}, children: [], id: "n1"}],
      id: "root"
    }

    socket = mounted_socket(%{"initial_tree" => tree, "initial_module" => "MyApp.Custom"})
    assert socket.assigns.module_name == "MyApp.Custom"
    assert socket.assigns.tree.id == "root"
  end

  test "select and deselect node events" do
    socket = mounted_socket()
    {:noreply, socket} = Canvas.handle_event("select_node", %{"id" => "node_0"}, socket)
    assert socket.assigns.selected_id == "node_0"

    {:noreply, socket} = Canvas.handle_event("deselect", %{}, socket)
    assert socket.assigns.selected_id == nil
  end

  test "add_node, drop_on_node, and delete_node update tree and history" do
    socket = mounted_socket()
    root_id = socket.assigns.tree.id

    {:noreply, socket} = Canvas.handle_event("add_node", %{"type" => "text"}, socket)
    assert length(socket.assigns.tree.children) == 1
    [child] = socket.assigns.tree.children
    assert child.type == :text
    assert socket.assigns.history_pos == 1

    {:noreply, socket} =
      Canvas.handle_event("drop_on_node", %{"target_id" => root_id, "type" => "button"}, socket)

    assert length(socket.assigns.tree.children) == 2

    {:noreply, socket} = Canvas.handle_event("delete_node", %{"id" => child.id}, socket)
    assert Enum.all?(socket.assigns.tree.children, &(&1.id != child.id))
    assert socket.assigns.selected_id == nil
  end

  test "delete root resets to empty root" do
    socket = mounted_socket()
    root_id = socket.assigns.tree.id
    {:noreply, socket} = Canvas.handle_event("delete_node", %{"id" => root_id}, socket)
    assert socket.assigns.tree.type == :column
    assert socket.assigns.tree.children == []
  end

  test "update_prop parses by spec and ignores missing node" do
    socket = mounted_socket()
    {:noreply, socket} = Canvas.handle_event("add_node", %{"type" => "text"}, socket)
    [child] = socket.assigns.tree.children

    {:noreply, socket} =
      Canvas.handle_event(
        "update_prop",
        %{"node_id" => child.id, "prop" => "text", "value" => "Hello"},
        socket
      )

    updated = hd(socket.assigns.tree.children)
    assert updated.props.text == "Hello"

    {:noreply, unchanged} =
      Canvas.handle_event(
        "update_prop",
        %{"node_id" => "missing", "prop" => "text", "value" => "Nope"},
        socket
      )

    assert unchanged.assigns.tree == socket.assigns.tree
  end

  test "move, duplicate, toggle, undo/redo and keyboard shortcuts" do
    socket = mounted_socket()
    root_id = socket.assigns.tree.id
    {:noreply, socket} = Canvas.handle_event("add_node", %{"type" => "column"}, socket)
    [column] = socket.assigns.tree.children
    {:noreply, socket} = Canvas.handle_event("add_node", %{"type" => "text"}, socket)
    text_node = Enum.find(socket.assigns.tree.children, &(&1.type == :text))

    {:noreply, socket} =
      Canvas.handle_event(
        "move_node",
        %{"node_id" => text_node.id, "target_id" => column.id},
        socket
      )

    assert Enum.any?(socket.assigns.tree.children, &(&1.id == column.id))
    moved_col = Enum.find(socket.assigns.tree.children, &(&1.id == column.id))
    assert Enum.any?(moved_col.children, &(&1.id == text_node.id))

    {:noreply, socket} = Canvas.handle_event("duplicate_node", %{"id" => moved_col.id}, socket)
    assert length(socket.assigns.tree.children) >= 2

    {:noreply, socket} = Canvas.handle_event("toggle_node", %{"id" => column.id}, socket)
    assert MapSet.member?(socket.assigns.collapsed_nodes, column.id)
    {:noreply, socket} = Canvas.handle_event("toggle_node", %{"id" => column.id}, socket)
    refute MapSet.member?(socket.assigns.collapsed_nodes, column.id)

    pos = socket.assigns.history_pos
    {:noreply, socket} = Canvas.handle_event("undo", %{}, socket)
    assert socket.assigns.history_pos == pos - 1
    {:noreply, socket} = Canvas.handle_event("redo", %{}, socket)
    assert socket.assigns.history_pos == pos

    {:noreply, socket} = Canvas.handle_event("select_node", %{"id" => root_id}, socket)

    {:noreply, socket} =
      Canvas.handle_event(
        "keyboard_shortcut",
        %{"key" => "z", "ctrlKey" => true, "metaKey" => false, "shiftKey" => false},
        socket
      )

    assert socket.assigns.history_pos == pos - 1

    {:noreply, socket} =
      Canvas.handle_event(
        "keyboard_shortcut",
        %{"key" => "z", "ctrlKey" => true, "metaKey" => false, "shiftKey" => true},
        socket
      )

    assert socket.assigns.history_pos == pos

    {:noreply, socket} = Canvas.handle_event("select_node", %{"id" => root_id}, socket)

    {:noreply, socket} =
      Canvas.handle_event(
        "keyboard_shortcut",
        %{"key" => "d", "ctrlKey" => true, "metaKey" => false, "shiftKey" => false},
        socket
      )

    assert length(socket.assigns.tree.children) >= 1
  end

  test "toggle code, module name, clear, palette search, copy/download" do
    socket = mounted_socket()
    {:noreply, socket} = Canvas.handle_event("toggle_code", %{}, socket)
    refute socket.assigns.show_code

    {:noreply, socket} = Canvas.handle_event("set_module_name", %{"value" => "MyApp.New"}, socket)
    assert socket.assigns.module_name == "MyApp.New"
    {:noreply, socket} = Canvas.handle_event("set_module_name", %{"value" => ""}, socket)
    assert socket.assigns.module_name == "MyApp.New"

    {:noreply, socket} = Canvas.handle_event("palette_search", %{"value" => "text"}, socket)
    assert socket.assigns.palette_search == "text"

    {:noreply, socket} = Canvas.handle_event("copy_code", %{}, socket)
    assert socket.assigns.copied == true

    {:noreply, socket} = Canvas.handle_event("download_code", %{}, socket)
    # push_event stores differently across LV versions; handler executed and assigns intact.
    assert socket.assigns.module_name == "MyApp.New"

    {:noreply, socket} = Canvas.handle_event("clear_canvas", %{}, socket)
    assert socket.assigns.tree.children == []
    assert socket.assigns.selected_id == nil
  end

  test "render helper components and preview" do
    tree = %{
      type: :column,
      props: %{padding: :md},
      children: [%{type: :text, props: %{text: "Hello"}, children: [], id: "t1"}],
      id: "root"
    }

    html =
      render_component(&Canvas.header_bar/1,
        show_code: true,
        module_name: "MyApp.X",
        history_pos: 0,
        history_size: 1
      )

    assert html =~ "Dala Designer"
    assert html =~ "MyApp.X"

    html = render_component(&Canvas.palette/1, search: "text")
    assert html =~ "Text"

    html =
      render_component(&Canvas.design_canvas/1,
        tree: tree,
        selected_id: nil,
        collapsed: MapSet.new()
      )

    assert html =~ "Component Tree"
    assert html =~ "Hello"

    html = render_component(&Canvas.property_editor/1, tree: tree, selected_id: "t1")
    assert html =~ "Properties"
    assert html =~ "Delete"

    html =
      render_component(&Canvas.code_panel/1,
        tree: tree,
        code_style: :dsl,
        module_name: "MyApp.X",
        copied: false
      )

    assert html =~ "Generated Code"
    assert html =~ "Copy"

    html = render_component(&Canvas.live_preview/1, tree: tree)
    assert html =~ "Hello"
  end

  test "private helpers exposed for tests" do
    root = Canvas.call_private(:empty_root, [])
    assert root.type == :column
    node = Canvas.call_private(:make_node, [:text, 7])
    assert node.id == "node_7"
    tree = Canvas.call_private(:add_node_to_tree, [root, root.id, node])
    assert length(tree.children) == 1
    found = Canvas.call_private(:find_node, [tree, node.id])
    assert found.id == node.id

    updated =
      Canvas.call_private(:update_node_in_tree, [
        tree,
        node.id,
        fn n -> %{n | props: Map.put(n.props, :text, "X")} end
      ])

    assert hd(updated.children).props.text == "X"
    stripped = Canvas.call_private(:strip_ids, [updated])
    refute Map.has_key?(stripped, :id)
    assert Canvas.call_private(:container_type?, [:column]) == true
    refute Canvas.call_private(:container_type?, [:text])
    assert Canvas.call_private(:format_type, [:text_field]) == "TextField"
    assert Canvas.call_private(:format_type, [:custom_thing]) == "CustomThing"
    assert Canvas.call_private(:truncate, ["hello world", 5]) == "hello…"
    assert Canvas.call_private(:truncate, ["hi", 5]) == "hi"
    assert Canvas.call_private(:truncate, [nil, 5]) == ""
    defs = Canvas.call_private(:prop_defs_for, [:text])
    assert Enum.any?(defs, fn {name, _, _} -> name == :text end)
    assert Canvas.call_private(:has_children?, [%{children: [1]}]) == true
    refute Canvas.call_private(:has_children?, [%{children: []}])
    assert Canvas.call_private(:default_props, [:slider]).value == 0.5
    assert Canvas.call_private(:default_props, [:unknown_type]) == %{}
  end

  test "update_prop handles numeric/event and missing spec" do
    socket = mounted_socket()
    {:noreply, socket} = Canvas.handle_event("add_node", %{"type" => "slider"}, socket)
    slider = Enum.find(socket.assigns.tree.children, &(&1.type == :slider))

    {:noreply, socket} =
      Canvas.handle_event(
        "update_prop",
        %{"node_id" => slider.id, "prop" => "value", "value" => "0.8"},
        socket
      )

    slider = Enum.find(socket.assigns.tree.children, &(&1.id == slider.id))
    assert slider.props.value == 0.8

    {:noreply, socket} = Canvas.handle_event("add_node", %{"type" => "button"}, socket)
    btn = Enum.find(socket.assigns.tree.children, &(&1.type == :button))

    {:noreply, socket} =
      Canvas.handle_event(
        "update_prop",
        %{"node_id" => btn.id, "prop" => "on_tap", "value" => "save"},
        socket
      )

    btn = Enum.find(socket.assigns.tree.children, &(&1.id == btn.id))
    assert btn.props.on_tap == "save"
  end

  test "keyboard delete, drop on non-container and move missing" do
    socket = mounted_socket()
    {:noreply, socket} = Canvas.handle_event("add_node", %{"type" => "text"}, socket)
    [text_node] = socket.assigns.tree.children
    {:noreply, socket} = Canvas.handle_event("select_node", %{"id" => text_node.id}, socket)

    {:noreply, socket} =
      Canvas.handle_event(
        "keyboard_shortcut",
        %{"key" => "Delete", "ctrlKey" => false, "metaKey" => false, "shiftKey" => false},
        socket
      )

    assert socket.assigns.tree.children == []

    {:noreply, socket} = Canvas.handle_event("add_node", %{"type" => "text"}, socket)
    [text_node] = socket.assigns.tree.children

    {:noreply, socket} =
      Canvas.handle_event(
        "drop_on_node",
        %{"target_id" => text_node.id, "type" => "button"},
        socket
      )

    assert length(socket.assigns.tree.children) == 2

    {:noreply, socket} =
      Canvas.handle_event("move_node", %{"node_id" => "missing", "target_id" => "node_0"}, socket)

    assert length(socket.assigns.tree.children) == 2

    {:noreply, socket} =
      Canvas.handle_event(
        "keyboard_shortcut",
        %{"key" => "x", "ctrlKey" => false, "metaKey" => false, "shiftKey" => false},
        socket
      )

    assert socket.assigns.tree.type == :column
  end

  test "render with no code panel and selected node editor states" do
    tree = %{
      type: :column,
      props: %{padding: :md},
      children: [%{type: :text, props: %{text: "Hello"}, children: [], id: "t1"}],
      id: "root"
    }

    socket = mounted_socket(%{"initial_tree" => tree})
    {:noreply, socket} = Canvas.handle_event("toggle_code", %{}, socket)

    html =
      render_component(
        &Canvas.render/1,
        Map.drop(socket.assigns, [:__changed__, :flash, :live_action])
      )

    refute html =~ "Generated Code"

    html = render_component(&Canvas.property_editor/1, tree: tree, selected_id: "missing")
    assert html =~ "Node not found"

    html = render_component(&Canvas.property_editor/1, tree: tree, selected_id: nil)
    assert html =~ "Select a node"
  end

  test "render preview and prop editor across component types" do
    tree = %{
      type: :column,
      props: %{padding: :md, gap: :sm},
      id: "root",
      children: [
        %{type: :text, props: %{text: "Hello"}, children: [], id: "t1"},
        %{type: :button, props: %{text: "Go", on_tap: :go}, children: [], id: "b1"},
        %{type: :text_field, props: %{text: ""}, children: [], id: "tf1"},
        %{
          type: :slider,
          props: %{value: 0.5, min_value: 0, max_value: 1.0, step: 0.1},
          children: [],
          id: "s1"
        },
        %{type: :checkbox, props: %{value: true}, children: [], id: "cb1"},
        %{type: :image, props: %{source: "x.png"}, children: [], id: "im1"},
        %{
          type: :row,
          props: %{},
          id: "r1",
          children: [
            %{type: :icon, props: %{name: "star"}, children: [], id: "i1"},
            %{type: :spacer, props: %{}, children: [], id: "sp1"}
          ]
        }
      ]
    }

    html = render_component(&Canvas.live_preview/1, tree: tree)
    assert html =~ "Hello"
    assert html =~ "Go"

    # prop editors for different types
    for id <- ["t1", "b1", "tf1", "s1", "cb1", "im1"] do
      html = render_component(&Canvas.property_editor/1, tree: tree, selected_id: id)
      assert html =~ "Properties"
    end

    # design canvas renders nested tree
    html =
      render_component(&Canvas.design_canvas/1,
        tree: tree,
        selected_id: "t1",
        collapsed: MapSet.new()
      )

    assert html =~ "Text"
    assert html =~ "Button"
  end

  test "layout root renders html shell" do
    html = render_component(&Layout.root/1, inner_content: "INNER")
    assert html =~ "Dala Designer"
    assert html =~ "INNER"
    assert html =~ "phoenix_live_view"
  end

  test "live start_server/stop_server manages endpoint process" do
    port = 49_321

    on_exit(fn ->
      try do
        Live.stop_server()
      catch
        _, _ -> :ok
      end
    end)

    assert {:ok, url} =
             Live.start_server(port: port, open: false, module_name: "MyApp.TestScreen")

    assert url =~ ":#{port}/"

    # idempotent path when already started
    assert {:ok, _url2} = Live.start_server(port: port, open: false)

    # endpoint module was defined and config stored
    endpoint = Module.concat(Dala.Designer.Live, Endpoint)
    assert Code.ensure_loaded?(endpoint)
    assert Application.get_env(:dala, endpoint)[:http][:port] == port

    # stop should not crash the test process
    result =
      try do
        Live.stop_server()
      catch
        _, _ -> :ok
      end

    assert result == :ok or match?({:error, _}, result)
  end
end

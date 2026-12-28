defmodule Dala.DesignerCanvasExtraCoverageTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest

  alias Dala.Designer.Canvas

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

  test "default_props and prop parsers cover all components/types" do
    for {name, _comp} <- Dala.Ui.Component.all() do
      assert is_map(Canvas.call_private(:default_props, [name]))
    end

    assert Canvas.call_private(:default_props, [:unknown]) == %{}

    parse = fn value, spec -> Canvas.call_private(:parse_prop_value, [value, spec]) end
    assert parse.("hello", {:name, :string, nil}) == "hello"
    assert parse.("", {:name, :atom, nil}) == nil
    assert parse.(":foo", {:name, :atom, nil}) == :foo
    assert parse.("42", {:name, :integer, nil}) == 42
    assert parse.("bad", {:name, :integer, nil}) == nil
    assert parse.("1.5", {:name, :float, nil}) == 1.5
    assert parse.("bad", {:name, :float, nil}) == nil
    assert parse.("true", {:name, :boolean, nil}) == true
    assert parse.("false", {:name, :boolean, nil}) == false
    assert parse.("tap", {:name, :event, nil}) == "tap"
    assert parse.("42", nil) == 42
    assert parse.("true", nil) == true
    assert parse.("false", nil) == false
    assert parse.("1.5", nil) == 1.5
    assert parse.("hello", nil) == "hello"
  end

  test "live preview renders all component branches and style helpers" do
    base_props = %{
      padding: :space_sm,
      padding_top: :space_xs,
      padding_right: :space_md,
      padding_bottom: :space_lg,
      padding_left: :space_xl,
      gap: :space_md,
      background: :primary,
      border_color: :surface,
      border_width: 1,
      corner_radius: :radius_md,
      width: true,
      height: false,
      fill_width: true,
      fill_height: false,
      text: "Hello <world>",
      title: "Title",
      src: "https://example.com/img.png",
      source: "https://example.com/img.png",
      placeholder: "Search",
      label: "Label",
      value: 42,
      visible: true,
      count: 3,
      message: "Msg",
      action_label: "Action",
      icon: "star",
      text_size: :xl,
      text_color: :primary,
      font_weight: "bold",
      text_align: "center",
      selected: true,
      name: "icon_name"
    }

    nodes =
      for {name, _comp} <- Dala.Ui.Component.all() do
        children =
          case name do
            :column -> [%{type: :text, props: %{text: "Child", text_size: :md}, children: []}]
            :row -> [%{type: :button, props: %{text: "Button"}, children: []}]
            :box -> [%{type: :spacer, props: %{}, children: []}]
            :scroll -> [%{type: :divider, props: %{}, children: []}]
            :modal -> [%{type: :text, props: %{text: "Modal"}, children: []}]
            :pressable -> [%{type: :text, props: %{text: "Press"}, children: []}]
            :safe_area -> [%{type: :text, props: %{text: "Safe"}, children: []}]
            :list -> [%{type: :text, props: %{text: "Item"}, children: []}]
            :card -> [%{type: :text, props: %{text: "Card"}, children: []}]
            :badge -> [%{type: :text, props: %{text: "Badge child"}, children: []}]
            _ -> []
          end

        %{type: name, props: base_props, children: children}
      end

    extras = [
      %{
        type: :text,
        props: %{text: "Size md", text_size: :md, text_color: :on_primary},
        children: []
      },
      %{
        type: :text,
        props: %{text: "Size sm", text_size: :sm, text_color: :on_surface},
        children: []
      },
      %{
        type: :text,
        props: %{text: "Size xs", text_size: :xs, text_color: :surface},
        children: []
      },
      %{type: :text, props: %{text: "Size int", text_size: 18, text_color: "red"}, children: []},
      %{
        type: :text,
        props: %{text: "Size unknown", text_size: :unknown, text_color: :unknown},
        children: []
      },
      %{type: :text, props: %{text: 123}, children: []},
      %{type: :button, props: %{}, children: []},
      %{type: :slider, props: %{}, children: []},
      %{type: :progress_bar, props: %{}, children: []},
      %{type: :text_field, props: %{}, children: []},
      %{type: :image, props: %{}, children: []},
      %{type: :webview, props: %{}, children: []},
      %{type: :checkbox, props: %{}, children: []},
      %{type: :checkbox, props: %{value: true}, children: []},
      %{type: :radio, props: %{}, children: []},
      %{type: :radio, props: %{selected: true}, children: []},
      %{type: :chip, props: %{}, children: []},
      %{type: :fab, props: %{}, children: []},
      %{type: :fab, props: %{text: "Add"}, children: []},
      %{type: :icon_button, props: %{}, children: []},
      %{type: :app_bar, props: %{}, children: []},
      %{type: :snackbar, props: %{visible: false}, children: []},
      %{
        type: :snackbar,
        props: %{visible: true, message: "Hi", action_label: "Act"},
        children: []
      },
      %{type: :snackbar, props: %{visible: true, message: "Hi"}, children: []},
      %{type: :badge, props: %{visible: false}, children: []},
      %{type: :unknown_widget, props: %{padding: :space_sm}, children: []},
      %{type: :column, props: %{padding: :unknown, width: 10}, children: nil}
    ]

    html =
      render_component(&Canvas.live_preview/1,
        tree: %{type: :column, props: %{}, children: nodes ++ extras}
      )

    assert html =~ "dala-column"
    assert html =~ "Unknown: unknown_widget"
    assert html =~ "dala-slider"
    assert html =~ "dala-progress-bar"
    assert html =~ "dala-webview"
    assert html =~ "dala-snackbar"
    assert html =~ "dala-badge"
    assert html =~ "dala-card"
    assert html =~ "dala-list"

    invalid_html = render_component(&Canvas.live_preview/1, tree: :invalid)
    refute invalid_html =~ "dala-"
  end

  test "prop_field fallback branch renders generic input" do
    node = %{id: "n1", type: :text, props: %{custom: %{a: 1}}, children: []}

    html =
      render_component(&Canvas.prop_field/1,
        node: node,
        prop_name: :custom,
        prop_type: :weird,
        default: nil
      )

    assert html =~ "prop-n1-custom"
    assert html =~ "custom"
  end

  test "canvas event handlers missing/edge branches and history cap" do
    socket = mounted_socket()
    root_id = socket.assigns.tree.id

    {:noreply, socket} =
      Canvas.handle_event(
        "update_prop",
        %{"node_id" => "missing", "prop" => "text", "value" => "x"},
        socket
      )

    assert Map.has_key?(socket.assigns.tree, :id)

    {:noreply, socket} =
      Canvas.handle_event("move_node", %{"node_id" => "missing", "target_id" => root_id}, socket)

    assert socket.assigns.tree.id == root_id

    {:noreply, socket} = Canvas.handle_event("duplicate_node", %{"id" => "missing"}, socket)
    assert socket.assigns.tree.id == root_id

    {:noreply, socket} = Canvas.handle_event("select_node", %{"id" => root_id}, socket)

    {:noreply, socket} =
      Canvas.handle_event(
        "keyboard_shortcut",
        %{"key" => "Delete", "ctrlKey" => false, "metaKey" => false, "shiftKey" => false},
        socket
      )

    assert socket.assigns.tree.children == []

    {:noreply, socket} = Canvas.handle_event("keyboard_shortcut", %{}, socket)
    assert socket.assigns.selected_id == nil

    {:noreply, socket} =
      Canvas.handle_event(
        "keyboard_shortcut",
        %{"key" => "z", "ctrlKey" => false, "metaKey" => false, "shiftKey" => false},
        socket
      )

    assert socket.assigns.history_pos >= 0

    # Trigger history cap (> 50 entries)
    socket =
      Enum.reduce(1..55, socket, fn _i, sock ->
        {:noreply, sock} = Canvas.handle_event("add_node", %{"type" => "text"}, sock)
        sock
      end)

    assert length(socket.assigns.history) <= 50

    assert length(
             Canvas.call_private(:find_node, [socket.assigns.tree, "missing"])
             |> List.wrap()
           ) == 0

    assert Canvas.call_private(:find_node, [%{id: "root"}, "missing"]) == nil

    assert Canvas.call_private(:remove_node_from_tree, [socket.assigns.tree, "missing"]).id ==
             socket.assigns.tree.id
  end
end

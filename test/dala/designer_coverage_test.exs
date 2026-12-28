defmodule Dala.DesignerCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.Designer
  alias Dala.Designer.Codegen

  defmodule ScreenWithRender do
    def render(_assigns) do
      %{
        type: :column,
        props: %{padding: :space_sm},
        children: [%{type: :text, props: %{text: "From module"}, children: []}]
      }
    end
  end

  defmodule ScreenWithoutRender do
    def other, do: :ok
  end

  defp node(type, props \\ %{}, children \\ []) do
    %{type: type, props: props, children: children}
  end

  defp all_components_tree do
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
      draggable: true,
      droppable: false,
      on_long_press: :long_press,
      on_swipe: :swipe,
      on_tap: :tap,
      on_change: :change,
      text: "Hello & <world>",
      title: "Title",
      value: true,
      placeholder: "Placeholder",
      label: "Label",
      selected: true,
      visible: true,
      count: 2,
      message: "Message",
      action_label: "Action",
      icon: "★",
      source: "https://example.com/a.png",
      url: "https://example.com",
      name: "star",
      columns: 3,
      selected_date: "2024-01-01",
      selected_time: "12:00"
    }

    component_nodes =
      for {name, comp} <- Dala.Ui.Component.all() do
        props = Map.merge(Map.get(comp, :defaults, %{}), base_props)
        children = if comp.category == :container, do: [node(:text, %{text: "Child"})], else: []
        node(name, props, children)
      end

    [
      node(:column, base_props, component_nodes),
      node(:grid, %{columns: 4, padding: :space_sm}, [node(:text, %{text: "Grid child"})]),
      node(:grid, %{padding: :space_sm}, []),
      node(:unknown_widget, base_props, [node(:text, %{text: "Unknown child"})]),
      node(:text, %{
        text: "styled",
        text_size: :xl,
        text_color: :primary,
        font_weight: "bold",
        text_align: "center",
        italic: true
      }),
      node(:text, %{text: "styled2", text_size: 20, text_color: "red"}),
      node(:text, %{text: "styled3", text_size: :lg, text_color: :on_primary}),
      node(:text, %{text: "styled4", text_size: :sm, text_color: :on_surface}),
      node(:text, %{text: "styled5", text_size: :xs, text_color: :surface}),
      node(:text, %{text: "styled6", text_size: :weird, text_color: :weird}),
      node(:text, %{}),
      node(:button, %{}),
      node(:button, %{title: "Button title", disabled: true}),
      node(:toggle, %{}),
      node(:switch, %{}),
      node(:slider, %{}),
      node(:progress_bar, %{}),
      node(:text_field, %{}),
      node(:icon, %{}),
      node(:checkbox, %{}),
      node(:radio, %{}),
      node(:chip, %{}),
      node(:fab, %{}),
      node(:icon_button, %{}),
      node(:segmented_button, %{}),
      node(:app_bar, %{}),
      node(:nav_drawer, %{}),
      node(:menu, %{}),
      node(:date_picker, %{}),
      node(:time_picker, %{}),
      node(:snackbar, %{}),
      node(:snackbar, %{visible: true}),
      node(:badge, %{count: 0, visible: false}),
      node(:tooltip, %{}),
      node(:bottom_sheet, %{}),
      node(:modal, %{}),
      node(:refresh_control, %{}),
      node(:refresh_control, %{refreshing: true}),
      node(:webview, %{}),
      node(:camera_preview, %{}),
      node(:image, %{src: "x.png"}),
      node(:card, %{padding: :space_sm}, [node(:text, %{text: "Card child"})]),
      node(:badge, %{count: 1, visible: true}, [node(:text, %{text: "Badge child"})]),
      node(:tooltip, %{visible: true, text: "Tip"}, [node(:text, %{text: "Tip child"})]),
      node(:bottom_sheet, %{visible: true}, [node(:text, %{text: "Sheet child"})]),
      node(:modal, %{visible: true}, [node(:text, %{text: "Modal child"})])
    ]
  end

  test "preview renders every component and styling branch" do
    html = Designer.preview(all_components_tree())
    assert html =~ "dala-column"
    assert html =~ "Unknown: unknown_widget"
    assert html =~ "dala-grid"
    assert html =~ "repeat(4, 1fr)"
    assert html =~ "dala-button"
    assert html =~ "disabled"
    assert html =~ "dala-text-field"
    assert html =~ "dala-slider"
    assert html =~ "dala-checkbox"
    assert html =~ "dala-radio"
    assert html =~ "chip-selected"
    assert html =~ "dala-icon-button selected"
    assert html =~ "dala-nav-drawer-overlay"
    assert html =~ "dala-menu"
    assert html =~ "dala-date-picker"
    assert html =~ "dala-time-picker"
    assert html =~ "dala-snackbar"
    assert html =~ "tooltip-text"
    assert html =~ "dala-bottom-sheet-overlay"
    assert html =~ "dala-modal-overlay"
    assert html =~ "Refreshing..."
  end

  test "preview accepts list, string-key map, and options" do
    tree = [
      node(:text, %{text: "List item"}),
      %{
        "type" => :column,
        "props" => %{"padding" => :space_md},
        "children" => [%{"type" => :text, "props" => %{"text" => "Nested"}, "children" => []}]
      },
      :invalid_node
    ]

    html = Designer.preview(tree, title: "Custom Title", show_tree: false)
    assert html =~ "Custom Title"
    assert html =~ "List item"
    assert html =~ "dala-column"
    refute html =~ "component-tree"
  end

  test "preview resolves screen modules and raises for invalid modules" do
    html = Designer.preview(ScreenWithRender)
    assert html =~ "From module"

    assert_raise ArgumentError, ~r/does not export render\/1/, fn ->
      Designer.preview(ScreenWithoutRender)
    end
  end

  test "preview_to_file, preview_and_open, open_in_browser, start_designer" do
    tmp = Path.join(System.tmp_dir!(), "dala_designer_test_#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    fake_bin = Path.join(tmp, "bin")
    File.mkdir_p!(fake_bin)
    marker = Path.join(tmp, "opened.txt")
    open_script = Path.join(fake_bin, "open")
    File.write!(open_script, "#!/bin/sh\necho \"$1\" > #{marker}\n")
    File.chmod!(open_script, 0o755)
    old_path = System.get_env("PATH")

    try do
      System.put_env("PATH", fake_bin <> ":" <> (old_path || ""))

      File.cd!(tmp, fn ->
        path =
          Designer.preview_to_file(node(:text, %{text: "Saved"}), "my_preview.html",
            show_tree: false
          )

        assert File.exists?(path)
        assert File.read!(path) =~ "Saved"

        assert :ok == Designer.preview_and_open(node(:text, %{text: "Open me"}))
        assert File.read!(marker) =~ "dala_preview.html"

        assert {_, 0} = Designer.open_in_browser("test.html")
      end)
    after
      if old_path, do: System.put_env("PATH", old_path), else: System.delete_env("PATH")
      File.rm_rf!(tmp)
    end

    assert {:ok, url} = Designer.start_designer(port: 49_323, open: false)
    assert url =~ "49323"

    try do
      Dala.Designer.Live.stop_server()
    catch
      _, _ -> :ok
    end
  end

  test "codegen covers list/string-key trees, event handlers, values, attributes, docs" do
    pid = self()

    tree = [
      %{
        "type" => :column,
        "props" => %{"padding" => :space_sm, "on_tap" => {pid, :container_tap}},
        "children" => [
          %{
            "type" => :button,
            "props" => %{"text" => "Click", "on_tap" => :click, "disabled" => true},
            "children" => []
          },
          %{"type" => :text, "props" => %{"text" => "Title & <tag>"}, "children" => []},
          %{
            "type" => :slider,
            "props" => %{
              "value" => 0.5,
              "min_value" => 0,
              "max_value" => 1.0,
              "on_change" => {pid, :slide},
              "extra" => [1, 2]
            },
            "children" => []
          },
          %{
            "type" => :text_field,
            "props" => %{"text" => "Input", "on_change" => :changed},
            "children" => []
          },
          %{
            "type" => :unknown_type,
            "props" => %{"padding" => :space_md, "on_tap" => :unknown_tap},
            "children" => []
          },
          %{
            "type" => :badge,
            "props" => %{},
            "children" => [%{"type" => :text, "props" => %{"text" => "Child"}, "children" => []}]
          }
        ]
      }
    ]

    source =
      Codegen.generate_dsl("MyApp.TestScreen", tree,
        attributes: [{:count, :integer, 0}, {:name, :string, nil}]
      )

    assert source =~ "defmodule MyApp.TestScreen do"
    assert source =~ "attribute :count, :integer, default: 0"
    assert source =~ "attribute :name, :string"
    assert source =~ "handle_event(:click"
    assert source =~ "handle_event(:container_tap"
    assert source =~ "handle_event(:slide"
    assert source =~ "handle_event(:changed"
    assert source =~ "on_tap: :unknown_tap"

    docs =
      Codegen.generate_dsl_with_docs("MyApp.DocsScreen", tree,
        attributes: [{:count, :integer, 0}]
      )

    assert docs =~ "@doc \"Triggered by:"
    assert docs =~ "handle_event(:click"

    simple =
      Codegen.generate_dsl(:atom_module, node(:column, %{}, [node(:text, %{text: "Only"})]))

    assert simple =~ "defmodule atom_module do"
    assert simple =~ "Only"

    empty_children = Codegen.generate_dsl("MyApp.Empty", node(:column, %{}, []))
    assert empty_children =~ "column"

    docs_empty =
      Codegen.generate_dsl_with_docs("MyApp.NoHandlers", node(:text, %{text: "No handlers"}))

    refute docs_empty =~ "handle_event"
  end
end

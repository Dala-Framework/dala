defmodule Dala.Ui.WidgetsRefactorGuardTest do
  use ExUnit.Case, async: true

  alias Dala.Ui.Widgets, as: W

  describe "characterization (task 1.1)" do
    test "layout/container representative node shape" do
      node =
        W.column([padding: :space_md, gap: :space_sm, accessibility_id: "col"], [
          W.text(text: "Hi")
        ])

      assert node.type == :column
      assert node.props.padding == :space_md
      assert node.props.gap == :space_sm
      assert node.props.accessibility_id == "col"
      assert [%{type: :text, props: %{text: "Hi"}, children: []}] = node.children
    end

    test "text/button representative node shape" do
      text = W.text(text: "Hello", variant: :title, selectable: true)
      assert text.type == :text
      assert text.props.text == "Hello"
      assert text.props.variant == :title
      assert text.props.selectable == true

      btn = W.button(text: "Save", on_tap: :save, variant: :outlined)
      assert btn.type == :button
      assert btn.props.text == "Save"
      assert btn.props.on_tap == :save
      assert btn.props.variant == :outlined
    end

    test "input/media/navigation/modal/native_view representatives" do
      input = W.text_field(placeholder: "Name", on_change: :name, secure: false)
      assert input.type == :text_field
      assert input.props.placeholder == "Name"

      img = W.image(src: "a.png", on_error: :err)
      assert img.type == :image
      assert img.props.src == "a.png"
      assert img.props.on_error == :err

      nav = W.app_bar(title: "Home")
      assert nav.type == :app_bar
      assert nav.props.title == "Home"

      modal = W.modal([visible: true], [W.text(text: "Body")])
      assert modal.type == :modal
      assert modal.props.visible == true
      assert length(modal.children) == 1

      nv = W.native_view(MyApp.Native, id: "n1")
      assert nv.type == :native_view
      assert nv.props.module == MyApp.Native
      assert nv.props.id == "n1"
    end
  end

  describe "normalization/variants (task 1.2)" do
    test "keyword and map inputs normalize equivalently" do
      assert W.row([gap: 8], []) == W.row(%{gap: 8}, [])
      assert W.text(text: "A", text_size: :lg) == W.text(%{text: "A", text_size: :lg})
    end

    test "variant presets and accessibility/gesture props pass through" do
      presets = W.variant_presets()
      assert is_map(presets)
      assert Map.has_key?(presets, :heading)

      node =
        W.column(
          [
            on_tap: :go,
            on_long_press: :hold,
            accessibility_id: "go",
            accessibility_label: "Go now"
          ],
          []
        )

      assert node.props.on_tap == :go
      assert node.props.on_long_press == :hold
      assert node.props.accessibility_id == "go"
      assert node.props.accessibility_label == "Go now"
    end
  end

  describe "registry reconciliation (task 3.2)" do
    test "representative widget constructors accept core registry-declared props" do
      cases = [
        {:text, [:text, :text_size, :text_color, :font_weight]},
        {:button, [:text, :on_tap, :disabled, :background, :variant, :icon]},
        {:column, [:padding, :gap, :background, :fill_width, :fill_height, :spacing]},
        {:image, [:src, :width, :height]}
      ]

      for {name, core} <- cases do
        reg_props = Dala.Ui.Widgets.Helpers.registry_props(name)
        assert reg_props != []

        for k <- core do
          assert k in reg_props, "expected #{inspect(name)} registry to declare #{inspect(k)}"

          node =
            case name do
              :column -> W.column([{k, :__test__}], [])
              _ -> apply(W, name, [[{k, :__test__}]])
            end

          assert Map.has_key?(node.props, k),
                 "expected #{inspect(name)} widget to accept #{inspect(k)}"
        end
      end
    end
  end
end

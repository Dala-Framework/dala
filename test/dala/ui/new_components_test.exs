defmodule Dala.Ui.NewComponentsTest do
  use ExUnit.Case, async: true

  alias Dala.Ui.{Component, Widgets}

  @new_components [:dropdown_select, :link, :pager, :rich_text, :swipe_actions]

  test "registry exposes new components with metadata" do
    for name <- @new_components do
      comp = Component.get(name)
      assert comp, "missing component #{name}"
      assert comp.name == name
      assert comp.type == name
      assert length(comp.props) > 0
      assert comp.doc != ""
    end

    assert Component.get(:dropdown_select).category == :leaf
    assert Component.get(:link).category == :leaf
    assert Component.get(:rich_text).category == :leaf
    assert Component.get(:pager).category == :container
    assert Component.get(:swipe_actions).category == :container
  end

  test "widget constructors build expected node shapes" do
    assert Widgets.dropdown_select(
             label: "Country",
             options: [%{label: "VN", value: "vn"}],
             value: "vn",
             on_change: :country_changed
           ) == %{
             type: :dropdown_select,
             props: %{
               label: "Country",
               options: [%{label: "VN", value: "vn"}],
               value: "vn",
               on_change: :country_changed
             },
             children: []
           }

    assert Widgets.link(text: "Docs", url: "https://example.com") == %{
             type: :link,
             props: %{text: "Docs", url: "https://example.com"},
             children: []
           }

    assert Widgets.rich_text(text: "**Hello**") == %{
             type: :rich_text,
             props: %{text: "**Hello**"},
             children: []
           }

    assert Widgets.pager([index: 1, on_change: :page_changed], [Widgets.text(text: "P1")]) == %{
             type: :pager,
             props: %{index: 1, on_change: :page_changed},
             children: [
               %{type: :text, props: %{text: "P1", text_color: :on_surface}, children: []}
             ]
           }

    assert Widgets.swipe_actions([trailing_actions: [%{id: "delete"}]], [
             Widgets.text(text: "Row")
           ]) == %{
             type: :swipe_actions,
             props: %{trailing_actions: [%{id: "delete"}]},
             children: [
               %{type: :text, props: %{text: "Row", text_color: :on_surface}, children: []}
             ]
           }
  end

  test "dropdown_select/link/rich_text accept keyword and map props" do
    assert Widgets.dropdown_select(%{value: "x"}).props == %{value: "x"}
    assert Widgets.link(%{text: "x"}).props == %{text: "x"}
    assert Widgets.rich_text(%{spans: []}).props == %{spans: []}
  end
end

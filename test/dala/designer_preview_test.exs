defmodule Dala.DesignerPreviewTest do
  use ExUnit.Case, async: true

  test "preview renders valid UI tree with component text and props" do
    tree = %{
      type: :column,
      props: %{padding: :md, gap: :sm},
      children: [
        %{type: :text, props: %{text: "Hello Preview"}, children: []},
        %{type: :button, props: %{text: "Save", on_tap: :save}, children: []}
      ]
    }

    html = Dala.Designer.preview(tree)

    assert html =~ "Hello Preview"
    assert html =~ "Save"
    assert html =~ "dala-column"
    assert html =~ "data-on-tap=\"save\""
  end

  test "preview raises clear error for invalid source" do
    assert_raise ArgumentError, ~r/invalid preview source/, fn ->
      Dala.Designer.preview(123)
    end
  end
end

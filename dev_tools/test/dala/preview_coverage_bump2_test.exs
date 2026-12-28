defmodule Dala.Designer.CoverageBump2Test do
  use ExUnit.Case, async: false

  defmodule Demo do
    def render(_assigns), do: %{type: :text, props: %{text: "Demo"}, children: []}
  end

  test "preview accepts module and list trees and options" do
    html = Dala.Designer.preview(Demo, show_tree: false, title: "T")
    assert html =~ "Demo"
    refute html =~ "Component Tree"

    html2 = Dala.Designer.preview([%{type: :text, props: %{text: "A"}, children: []}])
    assert html2 =~ "A"
  end
end

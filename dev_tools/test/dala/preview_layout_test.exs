defmodule Dala.Designer.LayoutTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest

  test "renders root layout" do
    html = render_component(&Dala.Designer.Live.Layout.root/1, inner_content: "HELLO")
    assert html =~ "Dala Designer"
    assert html =~ "HELLO"
    assert html =~ "DesignCanvas"
  end
end

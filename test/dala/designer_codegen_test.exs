defmodule Dala.DesignerCodegenTest do
  use ExUnit.Case, async: true

  test "generate_code preserves hierarchy, props, and handler stubs" do
    tree = %{
      type: :column,
      props: %{padding: :md},
      children: [
        %{type: :text, props: %{text: "Hello"}, children: []},
        %{type: :button, props: %{text: "Save", on_tap: :save}, children: []}
      ]
    }

    source = Dala.Designer.generate_code(tree, "MyApp.HomeScreen")

    assert source =~ "defmodule MyApp.HomeScreen do"
    assert source =~ "use Dala.Spark.Dsl"
    assert source =~ "screen name: :home_screen do"
    refute source =~ "dala do"
    assert source =~ "column"
    assert source =~ "text \"Hello\""
    assert source =~ "button \"Save\""
    assert source =~ "on_tap: :save"
    assert source =~ "def handle_event(:save, _params, socket) do"
    assert source =~ "{:noreply, socket}"
  end
end

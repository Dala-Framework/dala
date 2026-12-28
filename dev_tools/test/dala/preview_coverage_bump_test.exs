defmodule Dala.Designer.CoverageBumpTest do
  use ExUnit.Case, async: false

  test "generate_code delegates to codegen" do
    ui = %{type: :text, props: %{text: "Hi"}, children: []}
    code = Dala.Designer.generate_code(ui, "MyApp.HelloScreen")
    assert code =~ "defmodule MyApp.HelloScreen"
    assert code =~ "text"
  end

  test "preview renders a UI map" do
    html = Dala.Designer.preview(%{type: :text, props: %{text: "Hello"}, children: []})
    assert html =~ "Hello"
    assert html =~ "<!DOCTYPE html>"
  end

  test "preview_to_file writes html and invalid source raises" do
    path = Path.join(System.tmp_dir!(), "dala_preview_test_#{System.unique_integer([:positive])}.html")
    on_exit(fn -> File.rm(path) end)
    written = Dala.Designer.preview_to_file(%{type: :text, props: %{text: "File"}, children: []}, Path.basename(path))
    assert File.exists?(written)
    assert File.read!(written) =~ "File"

    assert_raise ArgumentError, ~r/invalid preview source/, fn ->
      Dala.Designer.preview(123)
    end

    assert_raise ArgumentError, ~r/does not export render\/1/, fn ->
      Dala.Designer.preview(Enum)
    end
  end
end

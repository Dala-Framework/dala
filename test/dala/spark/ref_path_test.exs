defmodule Dala.Spark.RefPathTest do
  use ExUnit.Case, async: true

  alias Dala.Renderer

  describe "fetch_path/2" do
    test "resolves nested map paths" do
      assigns = %{user: %{name: "Ann", profile: %{city: "Hanoi"}}}

      assert Renderer.fetch_path(assigns, [:user, :name]) == "Ann"
      assert Renderer.fetch_path(assigns, [:user, :profile, :city]) == "Hanoi"
    end

    test "returns nil for missing intermediate segments without raising" do
      assert Renderer.fetch_path(%{user: nil}, [:user, :name]) == nil
      assert Renderer.fetch_path(%{}, [:user, :name]) == nil
      assert Renderer.fetch_path(nil, [:user]) == nil
    end

    test "resolves struct fields" do
      point = %URI{host: "example.com", path: "/docs"}

      assert Renderer.fetch_path(%{uri: point}, [:uri, :host]) == "example.com"
      assert Renderer.fetch_path(point, [:path]) == "/docs"
    end

    test "supports integer-indexed list segments" do
      assert Renderer.fetch_path(%{items: [%{name: "a"}, %{name: "b"}]}, [
               :items,
               1,
               :name
             ]) == "b"

      assert Renderer.fetch_path(%{items: []}, [:items, 3, :name]) == nil
    end

    test "returns the original value for an empty path" do
      value = %{a: 1}
      assert Renderer.fetch_path(value, []) == value
    end
  end
end

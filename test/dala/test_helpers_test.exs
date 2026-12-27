defmodule Dala.TestHelpersTest do
  @moduledoc """
  Pure helper functions of `Dala.Test` — no device or node required.
  """

  use ExUnit.Case, async: true

  alias Dala.Test

  describe "flatten_tree/1" do
    test "flattens a nested view tree into indexed paths" do
      tree = %{
        type: :window,
        children: [
          %{type: :label, label: "A", children: []},
          %{
            type: :column,
            children: [
              %{type: :button, label: "B", children: []}
            ]
          }
        ]
      }

      flat = Test.flatten_tree(tree)
      paths = Enum.map(flat, &elem(&1, 0))

      assert [] in paths
      assert [0] in paths
      assert [1] in paths
      assert [1, 0] in paths
    end

    test "strips the children key from flattened nodes but keeps everything else" do
      tree = %{type: :x, value: "v", children: [%{type: :y, children: []}]}

      [{[], root}, {[0], child}] = Test.flatten_tree(tree)

      refute Map.has_key?(root, :children)
      assert root.value == "v"
      assert child.type == :y
    end

    test "handles childless leaves and non-map input" do
      assert [{[], %{type: :leaf}}] = Test.flatten_tree(%{type: :leaf})
      assert :not_a_tree = Test.flatten_tree(:not_a_tree)
    end
  end

  describe "find_view/2 on a captured tree via flatten" do
    test "matches by label substring" do
      tree = %{
        children: [
          %{label: "Roll Dice", children: []},
          %{value: "reroll", children: []},
          %{label: "Settings", children: []}
        ]
      }

      matches =
        tree
        |> Test.flatten_tree()
        |> Enum.filter(fn {_path, node} ->
          String.contains?(to_string(node[:label] || ""), "oll") or
            String.contains?(to_string(node[:value] || ""), "oll")
        end)

      assert length(matches) == 2
    end
  end

  @node_tree %{
    type: :column,
    props: %{id: :root},
    children: [
      %{type: :text, props: %{id: :greeting, text: "Hello Dala"}, children: []},
      %{
        type: :row,
        props: %{},
        children: [
          %{type: :button, props: %{id: :save_button, text: "Save"}, children: []},
          %{type: :button, props: %{id: :cancel_button, text: "Cancel"}, children: []}
        ]
      }
    ]
  }

  describe "find_in_tree/2" do
    test "finds by text substring" do
      assert [{[0], node}] = Test.find_in_tree(@node_tree, "Hello")
      assert node.props.id == :greeting
    end

    test "finds by component id" do
      assert [{[1, 0], node}] = Test.find_in_tree(@node_tree, :save_button)
      assert node.props.text == "Save"
    end

    test "returns empty list when not found" do
      assert [] == Test.find_in_tree(@node_tree, "Missing")
      assert [] == Test.find_in_tree(@node_tree, :missing)
    end
  end

  describe "enrich_snapshot/2 and wait_until/2" do
    test "enrich_snapshot adds node and captured_at" do
      info = %{
        screen: MyApp.HomeScreen,
        assigns: %{count: 1},
        nav_history: [MyApp.HomeScreen],
        tree: @node_tree
      }

      snapshot = Test.enrich_snapshot(info, :demo@localhost)

      assert snapshot.screen == MyApp.HomeScreen
      assert snapshot.assigns == %{count: 1}
      assert snapshot.nav_history == [MyApp.HomeScreen]
      assert snapshot.tree == @node_tree
      assert snapshot.node == :demo@localhost
      assert %DateTime{} = snapshot.captured_at
    end

    test "wait_until returns success before timeout" do
      counter = :atomics.new(1, [])
      :atomics.put(counter, 1, 0)

      result =
        Test.wait_until(
          fn ->
            n = :atomics.add_get(counter, 1, 1)
            if n >= 3, do: %{count: n}
          end,
          timeout: 200,
          interval: 10
        )

      assert {:ok, %{count: count}} = result
      assert count >= 3
    end

    test "wait_until returns timeout with last observed value" do
      result = Test.wait_until(fn -> nil end, timeout: 30, interval: 5)

      assert {:timeout, nil} = result
    end
  end
end

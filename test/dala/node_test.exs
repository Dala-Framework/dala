defmodule Dala.NodeTest do
  use ExUnit.Case, async: true

  alias Dala.Node

  setup do
    Node.init_id_cache()
    Node.clear_id_cache()
    :ok
  end

  describe "from_map/2" do
    test "builds a node with defaults and generated nested ids" do
      node =
        Node.from_map(
          %{
            type: :column,
            props: %{padding: :md},
            children: [
              %{type: :text, props: %{text: "Hello"}},
              %{type: :button, props: %{title: "Click"}, id: "btn-1"}
            ]
          },
          "root"
        )

      assert %Node{id: "root", type: :column, props: %{padding: :md}} = node

      assert [%Node{id: "root:0", type: :text}, %Node{id: "btn-1", type: :button}] =
               node.children
    end

    test "uses map id or props id over default id" do
      assert %Node{id: "explicit"} = Node.from_map(%{type: :text, id: "explicit"}, "fallback")

      assert %Node{id: "prop-id"} =
               Node.from_map(%{type: :text, props: %{id: "prop-id"}}, "fallback")
    end

    test "handles missing props/children" do
      node = Node.from_map(%{type: :box}, "root")

      assert node.props == %{}
      assert node.children == []
    end
  end

  describe "to_map/1" do
    test "round-trips through map shape used by renderer" do
      node = %Node{
        id: "root",
        type: :row,
        props: %{gap: 8},
        children: [%Node{id: "child", type: :text, props: %{text: "hi"}, children: []}]
      }

      assert Node.to_map(node) == %{
               type: :row,
               props: %{gap: 8, id: "root"},
               children: [%{type: :text, props: %{text: "hi", id: "child"}, children: []}]
             }
    end

    test "preserves existing id prop when putting id" do
      node = %Node{id: "id1", type: :text, props: %{id: "old", text: "x"}, children: []}
      assert Node.to_map(node).props.id == "id1"
    end
  end

  describe "stable_id/1" do
    test "returns deterministic u64 for same input" do
      a = Node.stable_id("hello")
      b = Node.stable_id("hello")
      c = Node.stable_id(:hello)
      d = Node.stable_id("world")

      assert is_integer(a)
      assert a == b
      assert a == c
      refute a == d
      assert a >= 0
    end

    test "uses cache and can be cleared" do
      assert Node.stable_id("cached") == Node.stable_id("cached")
      assert [{"cached", _}] = :ets.lookup(:dala_id_cache, "cached")

      assert :ok = Node.clear_id_cache()
      assert [] == :ets.lookup(:dala_id_cache, "cached")
    end
  end

  describe "compute_layout_hash/1" do
    test "changes when layout-relevant props change" do
      base = %Node{id: "n", type: :box, props: %{width: 10, height: 20}, children: []}
      same = %Node{id: "n2", type: :box, props: %{width: 10, height: 20}, children: []}
      changed = %Node{id: "n", type: :box, props: %{width: 11, height: 20}, children: []}

      child_changed = %Node{
        base
        | children: [%Node{id: "c", type: :text, props: %{}, children: []}]
      }

      assert Node.compute_layout_hash(base) == Node.compute_layout_hash(same)
      refute Node.compute_layout_hash(base) == Node.compute_layout_hash(changed)
      refute Node.compute_layout_hash(base) == Node.compute_layout_hash(child_changed)
    end

    test "ignores non-layout props" do
      a = %Node{id: "a", type: :text, props: %{text: "a", width: 10}, children: []}
      b = %Node{id: "b", type: :text, props: %{text: "b", width: 10}, children: []}

      assert Node.compute_layout_hash(a) == Node.compute_layout_hash(b)
    end

    test "matches canonical golden layout hash vectors" do
      text = %Node{id: "t", type: :text, props: %{}, children: []}

      column = %Node{
        id: "c",
        type: :column,
        props: %{
          width: 10.5,
          padding: 4.0,
          flex_grow: 1.0,
          flex_direction: :row,
          justify_content: :center,
          align_items: :stretch
        },
        children: []
      }

      assert Node.compute_layout_hash(text) == 7_749_659_841_053_762_203
      assert Node.compute_layout_hash(column) == 5_435_903_667_965_842_095
      assert Dala.Protocol.Hash.layout_hash(:text, %{}, []) == 7_749_659_841_053_762_203
    end
  end
end

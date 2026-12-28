defmodule Dala.Protocol.VectorsTest do
  use ExUnit.Case, async: true

  alias Dala.Protocol.Vectors
  alias Dala.Ui.Renderer.{Decoder, Protocol}

  test "valid golden vectors decode to expected Elixir structures" do
    vectors = Vectors.load_all()
    assert vectors != []

    for %{name: name, binary: binary, expected: expected} <- vectors do
      case expected["message"] do
        "full_tree" ->
          assert {:ok, state} = Decoder.decode_tree(binary), "failed: #{name}"
          assert normalize_tree(state) == expected, "mismatch: #{name}"

        "patch_frame" ->
          assert {:ok, ops} = Decoder.decode_frame(binary), "failed: #{name}"
          assert normalize_ops(ops) == expected["ops"], "mismatch: #{name}"
          assert File.exists?(Path.join(Vectors.dir(), expected["base"]))

        "malformed" ->
          assert_error_matches(name, binary, expected["error_kind"])
      end
    end
  end

  test "deep and wide tree vector includes parent and child links" do
    vector = Enum.find(Vectors.load_all(), &(&1.name == "full_tree_deep_wide_v5.bin"))
    nodes = vector.expected["nodes"]
    root = Enum.find(nodes, &(&1["parent"] == nil))
    assert root["kind"] == "column"
    assert length(root["children"]) == 2

    leaf = Enum.find(nodes, &(&1["kind"] == "button"))
    assert leaf["parent"] == Dala.Node.stable_id("card")
    assert leaf["props"]["text"] == "Continue"
    assert leaf["events"] == [%{"kind" => "tap", "reg_id" => 42}]
  end

  test "all 58 catalog kinds are covered by full-tree vectors" do
    vector = Enum.find(Vectors.load_all(), &(&1.name == "full_tree_all_kinds_v5.bin"))
    kinds = vector.expected["nodes"] |> Enum.map(& &1["kind"]) |> MapSet.new()

    for kind <- Protocol.kind_order() do
      assert MapSet.member?(kinds, Atom.to_string(kind))
    end

    assert MapSet.size(kinds) == length(Protocol.kind_order())
  end

  test "every canonical event kind is covered by the all-props vector" do
    vector = Enum.find(Vectors.load_all(), &(&1.name == "full_tree_all_props_v5.bin"))
    node = Enum.find(vector.expected["nodes"], &(&1["kind"] == "dropdown_select"))
    event_kinds = node["events"] |> Enum.map(& &1["kind"]) |> MapSet.new()

    for kind <- Protocol.event_kind_order() do
      assert MapSet.member?(event_kinds, Atom.to_string(kind))
    end
  end

  test "every canonical property tag is covered by the all-props vector" do
    vector = Enum.find(Vectors.load_all(), &(&1.name == "full_tree_all_props_v5.bin"))
    node = Enum.find(vector.expected["nodes"], &(&1["kind"] == "dropdown_select"))
    prop_keys = node["props"] |> Map.keys() |> MapSet.new()

    canonical_names =
      Protocol.property_types()
      |> Map.keys()
      |> Enum.filter(&(&1 <= 64))
      |> Enum.map(&Protocol.tag_to_property/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.map(&Atom.to_string/1)

    for prop_name <- canonical_names do
      assert MapSet.member?(prop_keys, prop_name), "missing prop #{prop_name} in vector"
    end
  end

  test "patch_ops vector covers every v5 opcode" do
    vector = Enum.find(Vectors.load_all(), &(&1.name == "patch_ops_v5.bin"))
    ops = vector.expected["ops"] |> Enum.map(& &1["op"]) |> MapSet.new()

    expected_ops = Protocol.opcodes() |> Map.keys() |> Enum.map(&Atom.to_string/1)
    assert MapSet.equal?(ops, MapSet.new(expected_ops))
  end

  test "malformed vectors cover version, kind, opcode, mask, and truncation errors" do
    malformed =
      Vectors.load_all()
      |> Enum.filter(&(&1.expected["message"] == "malformed"))
      |> Enum.map(& &1.expected["error_kind"])
      |> MapSet.new()

    assert MapSet.subset?(
             MapSet.new([
               "unsupported_version",
               "unknown_node_kind",
               "unknown_opcode",
               "field_mask_mismatch",
               "protocol_error"
             ]),
             malformed
           )
  end

  defp assert_error_matches(_name, binary, "stale_generation") do
    base = Enum.find(Vectors.load_all(), &(&1.name == "patch_ops_base_v5.bin"))
    {:ok, tree} = Decoder.decode_tree(base.binary)
    {:ok, _ops, generation} = Decoder.decode_frame_with_generation(binary)
    assert generation <= tree.generation
  end

  defp assert_error_matches(name, binary, "unsupported_version") do
    assert {:error, {:protocol_error, {:unsupported_version, 4}}} = decode_malformed(name, binary)
  end

  defp assert_error_matches(name, binary, "unknown_node_kind") do
    assert {:error, {:protocol_error, {:unknown_node_kind, 250}}} =
             decode_malformed(name, binary)
  end

  defp assert_error_matches(name, binary, "unknown_opcode") do
    assert {:error, {:protocol_error, {:unknown_opcode, 0x7F}}} =
             decode_malformed(name, binary)
  end

  defp assert_error_matches(name, binary, "field_mask_mismatch") do
    assert {:error, {:protocol_error, {:field_mask_mismatch, _mask, _expected}}} =
             decode_malformed(name, binary)
  end

  defp assert_error_matches(name, binary, "protocol_error") do
    assert {:error, {:protocol_error, _reason}} = decode_malformed(name, binary)
  end

  defp decode_malformed(name, binary) do
    if String.contains?(name, ["unknown_opcode", "field_mask", "stale_generation"]) do
      Decoder.decode_frame(binary)
    else
      Decoder.decode_tree(binary)
    end
  end

  defp normalize_tree(state) do
    %{
      "message" => "full_tree",
      "generation" => state.generation,
      "root_id" => state.root_id,
      "nodes" =>
        state.nodes |> Map.values() |> Enum.map(&normalize_node/1) |> Enum.sort_by(& &1["id"])
    }
  end

  defp normalize_node(node) do
    %{
      "id" => node.id,
      "kind" => to_string(node.kind),
      "layout_hash" => node.layout_hash,
      "parent" => node.parent,
      "children" => node.children,
      "props" => normalize_props(node.props),
      "events" =>
        Enum.map(node.events || [], fn {kind, reg_id} ->
          %{"kind" => to_string(kind), "reg_id" => reg_id}
        end)
    }
  end

  defp normalize_props(props) do
    Map.new(props, fn {key, value} -> {to_string(key), normalize_value(value)} end)
  end

  defp normalize_value(value) when is_atom(value) do
    cond do
      is_boolean(value) or is_nil(value) -> value
      true -> Atom.to_string(value)
    end
  end

  defp normalize_value(value) when is_map(value) do
    Map.new(value, fn {key, val} -> {to_string(key), normalize_value(val)} end)
  end

  defp normalize_value(value) when is_list(value), do: Enum.map(value, &normalize_value/1)

  defp normalize_value(value) when is_binary(value) do
    if String.valid?(value), do: value, else: Base.encode64(value)
  end

  defp normalize_value(value), do: value

  defp normalize_ops(ops), do: Enum.map(ops, &normalize_op/1)

  defp normalize_op(%{op: :create_node} = op) do
    %{
      "op" => "create_node",
      "parent" => op.parent,
      "index" => op.index,
      "node" => normalize_node(op.node),
      "subtree_ids" => op.nodes |> Map.keys() |> Enum.sort()
    }
  end

  defp normalize_op(%{op: :replace_node} = op) do
    %{
      "op" => "replace_node",
      "id" => op.id,
      "node" => normalize_node(op.node),
      "subtree_ids" => op.nodes |> Map.keys() |> Enum.sort()
    }
  end

  defp normalize_op(%{op: :register_string} = op) do
    %{"op" => "register_string", "id" => op.id, "text" => op.text}
  end

  defp normalize_op(%{op: :update} = op) do
    %{"op" => "update", "id" => op.id, "props" => normalize_props(op.props)}
  end

  defp normalize_op(%{op: :patch_node} = op) do
    %{
      "op" => "patch_node",
      "id" => op.id,
      "mask" => op.mask,
      "props" => normalize_props(op.props)
    }
  end

  defp normalize_op(%{op: :set_text} = op) do
    %{"op" => "set_text", "id" => op.id, "text" => op.text}
  end

  defp normalize_op(%{op: :set_style} = op) do
    %{"op" => "set_style", "id" => op.id, "props" => normalize_props(op.props)}
  end

  defp normalize_op(%{op: :remove} = op) do
    %{"op" => "remove", "id" => op.id}
  end

  defp normalize_op(%{op: :update_events} = op) do
    %{
      "op" => "update_events",
      "id" => op.id,
      "events" =>
        Enum.map(op.events, fn {kind, reg_id} ->
          %{"kind" => to_string(kind), "reg_id" => reg_id}
        end)
    }
  end

  defp normalize_op(%{op: :event} = op) do
    %{
      "op" => "event",
      "target_id" => op.target_id,
      "event_type" => op.event_type,
      "timestamp" => op.timestamp,
      "payload" => normalize_value(op.payload)
    }
  end
end

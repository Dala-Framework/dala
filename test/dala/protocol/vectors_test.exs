defmodule Dala.Protocol.VectorsTest do
  use ExUnit.Case, async: true
  import Bitwise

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

  test "scalar full-tree vector covers every scalar kind and records scalar kinds" do
    vector = Enum.find(Vectors.load_all(), &(&1.name == "full_tree_scalar_values_v5.bin"))
    nodes = vector.expected["nodes"]

    scalar_nodes = Enum.filter(nodes, &Map.has_key?(&1, "scalar_kinds"))

    assert MapSet.new(scalar_nodes, & &1["scalar_kinds"]["value"]) ==
             MapSet.new(["string", "bool", "int64", "float64"])

    assert Enum.find(nodes, &(&1["id"] == Dala.Node.stable_id("scalar-empty-string")))["props"][
             "value"
           ] == ""

    assert Enum.find(nodes, &(&1["id"] == Dala.Node.stable_id("scalar-string")))["props"][
             "value"
           ] == "héllo ✓"

    assert Enum.find(nodes, &(&1["id"] == Dala.Node.stable_id("scalar-bool-true")))["props"][
             "value"
           ] == true

    assert Enum.find(nodes, &(&1["id"] == Dala.Node.stable_id("scalar-bool-false")))[
             "scalar_kinds"
           ]["value"] == "bool"

    assert Enum.find(nodes, &(&1["id"] == Dala.Node.stable_id("scalar-int-large")))["props"][
             "value"
           ] == 5_000_000_000

    assert Enum.find(nodes, &(&1["id"] == Dala.Node.stable_id("scalar-float")))["scalar_kinds"][
             "value"
           ] == "float64"
  end

  test "patch scalar vector changes types with bit 24 and records scalar kinds" do
    vector = Enum.find(Vectors.load_all(), &(&1.name == "patch_scalar_v5.bin"))
    ops = vector.expected["ops"]

    assert length(ops) == 4
    assert Enum.all?(ops, &(&1["mask"] == 1 <<< 24))

    assert Enum.map(ops, & &1["scalar_kinds"]["value"]) ==
             ["bool", "string", "float64", "int64"]

    result_scalar_kinds =
      vector.expected["result_nodes"]
      |> Enum.filter(&Map.has_key?(&1, "scalar_kinds"))
      |> Map.new(&{&1["id"], &1["scalar_kinds"]["value"]})

    assert result_scalar_kinds[Dala.Node.stable_id("scalar-string")] == "bool"
    assert result_scalar_kinds[Dala.Node.stable_id("scalar-bool")] == "string"
    assert result_scalar_kinds[Dala.Node.stable_id("scalar-int")] == "float64"
    assert result_scalar_kinds[Dala.Node.stable_id("scalar-float")] == "int64"

    base = Enum.find(Vectors.load_all(), &(&1.name == "patch_scalar_base_v5.bin"))
    base_nodes = Map.new(base.expected["nodes"], &{&1["id"], &1})

    assert base_nodes[Dala.Node.stable_id("scalar-string")]["scalar_kinds"]["value"] == "string"
    assert base_nodes[Dala.Node.stable_id("scalar-bool")]["scalar_kinds"]["value"] == "bool"
    assert base_nodes[Dala.Node.stable_id("scalar-int")]["scalar_kinds"]["value"] == "int64"
    assert base_nodes[Dala.Node.stable_id("scalar-float")]["scalar_kinds"]["value"] == "float64"
  end

  test "every tag 25 prop in vector expectations records its scalar kind" do
    for %{name: name, expected: expected} <- Vectors.load_all(),
        expected["message"] in ["full_tree", "patch_frame"] do
      nodes =
        case expected["message"] do
          "full_tree" -> expected["nodes"]
          "patch_frame" -> expected["result_nodes"]
        end

      for node <- nodes do
        assert_scalar_kind_recorded(name, node)
      end

      if expected["message"] == "patch_frame" do
        for op <- expected["ops"] do
          assert_scalar_kind_recorded(name, op)
        end
      end
    end
  end

  test "malformed vectors cover version, kind, opcode, mask, truncation, and scalar errors" do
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
               "protocol_error",
               "invalid_scalar_marker",
               "invalid_scalar_width",
               "invalid_scalar_bool",
               "invalid_utf8",
               "non_finite_float"
             ]),
             malformed
           )
  end

  defp assert_scalar_kind_recorded(vector_name, item) do
    props = item["props"] || %{}

    if Map.has_key?(props, "value") do
      assert is_map(item["scalar_kinds"]),
             "#{vector_name}: tag 25 missing scalar_kinds for #{inspect(item["id"])}"

      assert item["scalar_kinds"]["value"] == json_scalar_kind(props["value"]),
             "#{vector_name}: tag 25 scalar_kind mismatch for #{inspect(item["id"])}"
    end
  end

  defp json_scalar_kind(value) when is_binary(value), do: "string"
  defp json_scalar_kind(value) when is_boolean(value), do: "bool"
  defp json_scalar_kind(value) when is_integer(value), do: "int64"
  defp json_scalar_kind(value) when is_float(value), do: "float64"
  defp json_scalar_kind(_), do: nil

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

  defp assert_error_matches(name, binary, "invalid_scalar_marker") do
    assert {:error, {:protocol_error, {:invalid_scalar_marker, 25, 0x7F}}} =
             decode_malformed(name, binary)
  end

  defp assert_error_matches(name, binary, "invalid_scalar_width") do
    assert {:error, {:protocol_error, {:invalid_scalar_width, 25, 0x03, 3}}} =
             decode_malformed(name, binary)
  end

  defp assert_error_matches(name, binary, "invalid_scalar_bool") do
    assert {:error, {:protocol_error, {:invalid_scalar_bool, 25, 2}}} =
             decode_malformed(name, binary)
  end

  defp assert_error_matches(name, binary, "invalid_utf8") do
    assert {:error, {:protocol_error, {:invalid_utf8, 25}}} = decode_malformed(name, binary)
  end

  defp assert_error_matches(name, binary, "non_finite_float") do
    assert {:error, {:protocol_error, {:non_finite_float, 25}}} =
             decode_malformed(name, binary)
  end

  defp assert_error_matches(name, binary, "protocol_error") do
    assert {:error, {:protocol_error, _reason}} = decode_malformed(name, binary)
  end

  defp decode_malformed(name, binary) do
    if String.contains?(name, [
         "unknown_opcode",
         "field_mask",
         "stale_generation",
         "scalar_patch"
       ]) do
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
    props = normalize_props(node.props)

    %{
      "id" => node.id,
      "kind" => to_string(node.kind),
      "layout_hash" => node.layout_hash,
      "parent" => node.parent,
      "children" => node.children,
      "props" => props,
      "events" =>
        Enum.map(node.events || [], fn {kind, reg_id} ->
          %{"kind" => to_string(kind), "reg_id" => reg_id}
        end)
    }
    |> maybe_put_scalar_kinds(props)
  end

  defp maybe_put_scalar_kinds(item, props) do
    case json_scalar_kind(Map.get(props, "value")) do
      nil -> item
      kind -> Map.put(item, "scalar_kinds", %{"value" => kind})
    end
  end

  defp maybe_put_op_scalar_kinds(op, props) do
    case json_scalar_kind(Map.get(props, "value")) do
      nil -> op
      kind -> Map.put(op, "scalar_kinds", %{"value" => kind})
    end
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
    props = normalize_props(op.props)
    %{"op" => "update", "id" => op.id, "props" => props} |> maybe_put_op_scalar_kinds(props)
  end

  defp normalize_op(%{op: :patch_node} = op) do
    props = normalize_props(op.props)

    %{
      "op" => "patch_node",
      "id" => op.id,
      "mask" => op.mask,
      "props" => props
    }
    |> maybe_put_op_scalar_kinds(props)
  end

  defp normalize_op(%{op: :set_text} = op) do
    %{"op" => "set_text", "id" => op.id, "text" => op.text}
  end

  defp normalize_op(%{op: :set_style} = op) do
    props = normalize_props(op.props)
    %{"op" => "set_style", "id" => op.id, "props" => props} |> maybe_put_op_scalar_kinds(props)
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

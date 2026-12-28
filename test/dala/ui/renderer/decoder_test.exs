defmodule Dala.Ui.Renderer.DecoderTest do
  use ExUnit.Case, async: true

  alias Dala.Ui.Renderer.{Decoder, Encoder, Protocol}

  defp header(msg_type, count, generation \\ 1) do
    <<0xDA, 0xA1, 5::little-16, 0::little-16, Protocol.msg_type(msg_type)::8, 0::8,
      generation::little-64, count::little-32>>
  end

  test "round-trips a deep tree with props and parent links" do
    tree = %Dala.Node{
      id: "root",
      type: :column,
      props: %{padding: 8.0, background: "blue"},
      children: [
        %Dala.Node{
          id: "row",
          type: :row,
          props: %{flex_direction: :row},
          children: [
            %Dala.Node{id: "leaf", type: :text, props: %{text: "Hello"}, children: []}
          ]
        }
      ]
    }

    binary = Encoder.encode_tree(tree)
    assert {:ok, state} = Decoder.decode_tree(binary)
    assert map_size(state.nodes) == 3

    root = Map.fetch!(state.nodes, state.root_id)
    assert root.kind == :column
    assert root.parent == nil
    assert root.props.padding == 8.0
    assert root.props.background == "blue"

    [row_id | _] = root.children
    row = Map.fetch!(state.nodes, row_id)
    assert row.parent == state.root_id
    assert row.kind == :row
    assert row.props.flex_direction == :row

    [leaf_id] = row.children
    leaf = Map.fetch!(state.nodes, leaf_id)
    assert leaf.parent == row_id
    assert leaf.props.text == "Hello"
  end

  test "decodes a patch frame containing all opcodes" do
    node = %Dala.Node{id: "child", type: :text, props: %{text: "New"}, children: []}

    patches = [
      {:insert, "root", 1, node},
      {:remove, "old"},
      {:update_props, "root", %{text: "Updated"}},
      {:patch_node, "root", Protocol.field_mask_bit(:text), %{text: "Masked"}},
      {:replace, "rep", %Dala.Node{id: "rep", type: :button, props: %{text: "Go"}, children: []}}
    ]

    binary = Encoder.encode_frame(patches)
    assert {:ok, ops} = Decoder.decode_frame(binary)
    assert Enum.map(ops, & &1.op) == [:create_node, :remove, :update, :patch_node, :replace_node]
    assert Enum.at(ops, 0).node.kind == :text
    assert Enum.at(ops, 3).props.text == "Masked"
    assert Enum.at(ops, 4).node.kind == :button
  end

  test "decodes register_string followed by interned property reference" do
    id = Encoder.hash_id("node")

    frame =
      IO.iodata_to_binary([
        header(:patch_frame, 2, 2),
        # REGISTER_STRING id=7 "Hello"
        <<Protocol.opcode(:register_string), 7::little-16, 5::little-16, "Hello">>,
        # UPDATE id with one interned text prop tag 128
        <<Protocol.opcode(:update), id::little-64, 1::little-16, 128, 2::little-16, 7::little-16>>
      ])

    assert {:ok, [register_op, update_op]} = Decoder.decode_frame(frame)
    assert register_op == %{op: :register_string, id: 7, text: "Hello"}
    assert update_op.op == :update
    assert update_op.props.text == "Hello"
  end

  test "skips unknown property tags using TLV length" do
    id = Encoder.hash_id("node")

    tree =
      IO.iodata_to_binary([
        header(:full_tree, 1, 2),
        # node: id, kind text, layout_hash, prop_count 2
        <<id::little-64, Protocol.kind_to_byte(:text), 0::little-64, 2::little-16>>,
        # unknown tag 99 with 3 bytes payload
        <<99, 3::little-16, "abc">>,
        # known text tag 1 with "Hi"
        <<Protocol.property_to_tag(:text), 2::little-16, "Hi">>,
        <<0::little-16, 0::little-32>>
      ])

    assert {:ok, state} = Decoder.decode_tree(tree)
    node = Map.fetch!(state.nodes, id)
    assert node.props == %{text: "Hi"}
  end

  test "rejects wrong protocol version with an explicit version error" do
    valid = Encoder.encode_tree(%Dala.Node{id: "root", type: :column, props: %{}, children: []})
    <<0xDA, 0xA1, _version::little-16, rest::binary>> = valid
    wrong_version = <<0xDA, 0xA1, 4::little-16, rest::binary>>

    assert {:error, {:protocol_error, {:unsupported_version, 4}}} =
             Decoder.decode_tree(wrong_version)
  end

  test "rejects truncated full-tree payloads at every boundary without raising" do
    binary =
      Encoder.encode_tree(%Dala.Node{
        id: "root",
        type: :column,
        props: %{padding: 4.0},
        children: [%Dala.Node{id: "leaf", type: :text, props: %{text: "Hi"}, children: []}]
      })

    for n <- 0..(byte_size(binary) - 1) do
      truncated = binary_part(binary, 0, n)
      assert {:error, {:protocol_error, _reason}} = Decoder.decode_tree(truncated)
    end
  end

  test "rejects truncated patch frames at every boundary without raising" do
    binary =
      Encoder.encode_frame([
        {:remove, "old"},
        {:insert, "root", 0,
         %Dala.Node{id: "new", type: :text, props: %{text: "Hi"}, children: []}}
      ])

    for n <- 0..(byte_size(binary) - 1) do
      truncated = binary_part(binary, 0, n)
      assert {:error, {:protocol_error, _reason}} = Decoder.decode_frame(truncated)
    end
  end

  test "rejects unknown and reserved opcodes" do
    for opcode <- [0x00, 0x7F, 0xFF] do
      frame = header(:patch_frame, 1, 2) <> <<opcode::8>>

      assert {:error, {:protocol_error, {:unknown_opcode, ^opcode}}} =
               Decoder.decode_frame(frame)
    end
  end

  test "rejects field mask that does not match payload tags" do
    binary =
      Encoder.encode_frame([
        {:patch_node, "root", Protocol.field_mask_bit(:text), %{label: "Mismatch"}}
      ])

    assert {:error, {:protocol_error, {:field_mask_mismatch, _mask, _expected}}} =
             Decoder.decode_frame(binary)
  end

  test "validates header limits and message types" do
    bad_magic =
      <<0x00, 0x00, 5::little-16, 0::little-16, 1::8, 0::8, 1::little-64, 0::little-32>>

    assert {:error, {:protocol_error, :invalid_magic}} = Decoder.decode_tree(bad_magic)

    wrong_type =
      <<0xDA, 0xA1, 5::little-16, 0::little-16, 2::8, 0::8, 1::little-64, 0::little-32>>

    assert {:error, {:protocol_error, {:unexpected_msg_type, 2}}} =
             Decoder.decode_tree(wrong_type)

    huge_count =
      <<0xDA, 0xA1, 5::little-16, 0::little-16, 1::8, 0::8, 1::little-64, 2_000_000::little-32>>

    assert {:error, {:protocol_error, {:limit_exceeded, :node_count}}} =
             Decoder.decode_tree(huge_count)
  end

  test "rejects child id mismatch and trailing bytes" do
    node_id = Encoder.hash_id("root")
    other_id = Encoder.hash_id("other")

    # Root declares child id=other_id but child record id=node_id mismatch
    mismatched =
      IO.iodata_to_binary([
        header(:full_tree, 2, 2),
        <<node_id::little-64, Protocol.kind_to_byte(:column), 0::little-64, 0::little-16,
          0::little-16>>,
        <<1::little-32, other_id::little-64>>,
        <<node_id::little-64, Protocol.kind_to_byte(:text), 0::little-64, 0::little-16,
          0::little-16>>,
        <<0::little-32>>
      ])

    assert {:error, {:protocol_error, {:child_id_mismatch, _, _}}} =
             Decoder.decode_tree(mismatched)

    valid = Encoder.encode_tree(%Dala.Node{id: "root", type: :column, props: %{}, children: []})

    assert {:error, {:protocol_error, {:trailing_bytes, 1}}} =
             Decoder.decode_tree(valid <> <<0>>)
  end

  test "round-trips event bindings and update_events op" do
    node = %Dala.Node{
      id: "root",
      type: :button,
      props: %{text: "Tap"},
      children: [],
      events: [{:tap, 11}, {:long_press, 12}]
    }

    binary = Encoder.encode_tree(node, 7)
    assert {:ok, state} = Decoder.decode_tree(binary)
    assert state.generation == 7
    decoded = Map.fetch!(state.nodes, state.root_id)
    assert decoded.events == [{:tap, 11}, {:long_press, 12}]

    frame = Encoder.encode_frame([{:update_events, "root", [{:change, 21}]}], 8)
    assert {:ok, [op]} = Decoder.decode_frame(frame)
    assert op == %{op: :update_events, id: Encoder.hash_id("root"), events: [{:change, 21}]}
  end
end

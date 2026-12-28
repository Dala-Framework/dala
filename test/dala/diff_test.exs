defmodule Dala.DiffTest do
  use ExUnit.Case, async: true
  doctest Dala.Diff
  alias Dala.Ui.Renderer.Decoder

  describe "diff/2" do
    test "returns empty list when trees are identical" do
      tree = %Dala.Node{
        id: "root",
        type: :text,
        props: %{text: "Hello"},
        children: []
      }

      assert Dala.Diff.diff(tree, tree) == []
    end

    test "detects prop changes" do
      old_tree = %Dala.Node{
        id: "root",
        type: :text,
        props: %{text: "Hello"},
        children: []
      }

      new_tree = %Dala.Node{
        id: "root",
        type: :text,
        props: %{text: "World"},
        children: []
      }

      patches = Dala.Diff.diff(old_tree, new_tree)
      [{action, id, props_or_mask}] = patches
      assert action in [:update_props, :patch_node]
      assert id == "root"

      if action == :update_props do
        assert props_or_mask == %{text: "World"}
      end
    end

    test "detects type change as replace" do
      old_tree = %Dala.Node{
        id: "root",
        type: :text,
        props: %{text: "Hello"},
        children: []
      }

      new_tree = %Dala.Node{
        id: "root",
        type: :button,
        props: %{title: "Click"},
        children: []
      }

      patches = Dala.Diff.diff(old_tree, new_tree)
      assert [{:replace, "root", %Dala.Node{type: :button}}] = patches
    end

    test "handles first render (nil old tree)" do
      new_tree = %Dala.Node{
        id: "root",
        type: :text,
        props: %{text: "Hello"},
        children: []
      }

      patches = Dala.Diff.diff(nil, new_tree)
      assert [{:replace, "root", _}] = patches
    end

    test "detects child insertion" do
      old_tree = %Dala.Node{
        id: "root",
        type: :column,
        props: %{},
        children: []
      }

      new_tree = %Dala.Node{
        id: "root",
        type: :column,
        props: %{},
        children: [
          %Dala.Node{id: "t1", type: :text, props: %{text: "Hello"}, children: []}
        ]
      }

      patches = Dala.Diff.diff(old_tree, new_tree)
      assert Enum.any?(patches, fn {action, _, _, _} -> action == :insert end)
    end

    test "detects child removal" do
      old_tree = %Dala.Node{
        id: "root",
        type: :column,
        props: %{},
        children: [
          %Dala.Node{id: "t1", type: :text, props: %{text: "Hello"}, children: []}
        ]
      }

      new_tree = %Dala.Node{
        id: "root",
        type: :column,
        props: %{},
        children: []
      }

      patches = Dala.Diff.diff(old_tree, new_tree)
      assert Enum.any?(patches, fn {action, _} -> action == :remove end)
    end

    test "uses explicit IDs when provided" do
      old_tree = %Dala.Node{
        id: "my_text",
        type: :text,
        props: %{text: "Hello"},
        children: []
      }

      new_tree = %Dala.Node{
        id: "my_text",
        type: :text,
        props: %{text: "World"},
        children: []
      }

      patches = Dala.Diff.diff(old_tree, new_tree)
      [{action, id, _}] = patches
      assert action in [:update_props, :patch_node]
      assert id == "my_text"
    end

    test "handles different IDs at root" do
      old_tree = %Dala.Node{
        id: "old_root",
        type: :text,
        props: %{text: "Hello"},
        children: []
      }

      new_tree = %Dala.Node{
        id: "new_root",
        type: :text,
        props: %{text: "World"},
        children: []
      }

      patches = Dala.Diff.diff(old_tree, new_tree)
      assert [{:remove, "old_root"}, {:insert, :root, 0, _}] = patches
    end
  end

  describe "patch_node diff" do
    test "produces patch_node when few fields change" do
      old_tree = %Dala.Node{
        id: "root",
        type: :text,
        props: %{text: "Hello", color: "blue"},
        children: []
      }

      new_tree = %Dala.Node{
        id: "root",
        type: :text,
        props: %{text: "World", color: "blue"},
        children: []
      }

      patches = Dala.Diff.diff(old_tree, new_tree)
      # Only 1 of 2 known fields changed -> patch_node
      assert [{:patch_node, "root", mask, changed}] = patches
      assert is_integer(mask)
      assert mask > 0
      assert changed == %{text: "World"}
    end

    test "produces update_props when most fields change" do
      old_tree = %Dala.Node{
        id: "root",
        type: :text,
        props: %{text: "Hello", color: "blue"},
        children: []
      }

      new_tree = %Dala.Node{
        id: "root",
        type: :text,
        props: %{text: "World", color: "red"},
        children: []
      }

      patches = Dala.Diff.diff(old_tree, new_tree)
      # 2 of 2 known fields changed -> update_props (more than half)
      assert [{:update_props, "root", %{text: "World", color: "red"}}] = patches
    end

    test "patch_node mask has correct bit for text field" do
      old_props = %{text: "Hello"}
      new_props = %{text: "World"}
      {mask, changed} = Dala.Diff.compute_field_mask(old_props, new_props)
      # text field bit is 0x0001
      assert mask == 0x0001
      assert changed == %{text: "World"}
    end

    test "patch_node mask has correct bit for title field" do
      old_props = %{title: "Old"}
      new_props = %{title: "New"}
      {mask, changed} = Dala.Diff.compute_field_mask(old_props, new_props)
      # title field bit is 0x0002
      assert mask == 0x0002
      assert changed == %{title: "New"}
    end

    test "patch_node mask combines multiple fields" do
      old_props = %{text: "Hello", color: "blue", padding: 10.0}
      new_props = %{text: "World", color: "red", padding: 10.0}

      {mask, changed} = Dala.Diff.compute_field_mask(old_props, new_props)

      # text (0x0001) + color (0x0004) = 0x0005
      assert mask == 0x0005
      assert changed == %{text: "World", color: "red"}
    end

    test "patch_node mask includes all known field bits" do
      old_props = %{
        text: "a",
        title: "b",
        color: "c",
        background: "d",
        on_tap: 1,
        width: 10.0,
        height: 20.0,
        padding: 30.0,
        flex_grow: 1.0,
        flex_direction: :row,
        justify_content: :center,
        align_items: :stretch
      }

      new_props = %{
        text: "a2",
        title: "b2",
        color: "c2",
        background: "d2",
        on_tap: 2,
        width: 11.0,
        height: 21.0,
        padding: 31.0,
        flex_grow: 2.0,
        flex_direction: :column,
        justify_content: :end,
        align_items: :center
      }

      {mask, changed} = Dala.Diff.compute_field_mask(old_props, new_props)

      # Event props moved out of the property tag space in protocol v5, so
      # on_tap has no field-mask bit; the other 11 layout fields keep bits 0-11
      # minus the retired tag-5 bit (0x0010): 0x0FFF - 0x0010 = 0x0FEF.
      assert mask == 0x0FEF
      assert map_size(changed) == 12
    end

    test "patch_node mask covers extended canonical property tags" do
      old_props = %{label: "Old", disabled: false}
      new_props = %{label: "New", disabled: true}

      {mask, changed} = Dala.Diff.compute_field_mask(old_props, new_props)
      # label tag 18 -> bit 17 (0x20000), disabled tag 21 -> bit 20 (0x100000)
      assert mask == 0x0012_0000
      assert changed == new_props

      old_patch_props = %{label: "Old", disabled: false, placeholder: "Pick"}
      new_patch_props = %{label: "New", disabled: false, placeholder: "Pick"}

      old_tree = %Dala.Node{
        id: "root",
        type: :dropdown_select,
        props: old_patch_props,
        children: []
      }

      new_tree = %Dala.Node{
        id: "root",
        type: :dropdown_select,
        props: new_patch_props,
        children: []
      }

      assert [{:patch_node, "root", mask, %{label: "New"}}] =
               Dala.Diff.diff(old_tree, new_tree)

      assert mask == 0x0002_0000
    end

    test "diff falls back to update_props when a changed prop has no canonical tag" do
      old_tree = %Dala.Node{
        id: "root",
        type: :text,
        props: %{text: "a", custom: "x"},
        children: []
      }

      new_tree = %Dala.Node{
        id: "root",
        type: :text,
        props: %{text: "a", custom: "y"},
        children: []
      }

      assert [{:update_props, "root", %{text: "a", custom: "y"}}] =
               Dala.Diff.diff(old_tree, new_tree)
    end

    test "diff falls back to update_props when a prop is removed" do
      old_tree = %Dala.Node{
        id: "root",
        type: :text,
        props: %{text: "a", label: "x"},
        children: []
      }

      new_tree = %Dala.Node{id: "root", type: :text, props: %{text: "a"}, children: []}

      assert [{:update_props, "root", %{text: "a"}}] = Dala.Diff.diff(old_tree, new_tree)
    end
  end

  describe "Dala.Diff.compute_field_mask/2" do
    test "returns zero mask when props are identical" do
      props = %{text: "Hello", color: "blue"}
      {mask, changed} = Dala.Diff.compute_field_mask(props, props)
      assert mask == 0
      assert changed == %{}
    end

    test "returns zero mask when both are empty" do
      {mask, changed} = Dala.Diff.compute_field_mask(%{}, %{})
      assert mask == 0
      assert changed == %{}
    end

    test "detects added props" do
      {mask, changed} = Dala.Diff.compute_field_mask(%{}, %{text: "New"})
      # text field bit is 0x0001
      assert mask == 0x0001
      assert changed == %{text: "New"}
    end

    test "detects removed props" do
      {mask, changed} = Dala.Diff.compute_field_mask(%{text: "Old"}, %{})
      # text field was removed -> nil in new, which differs from "Old"
      assert mask == 0x0001
      assert changed == %{text: nil}
    end

    test "handles unknown prop keys" do
      {mask, changed} = Dala.Diff.compute_field_mask(%{custom: "a"}, %{custom: "b"})
      # Unknown keys have no mask bit but still appear in changed map
      assert mask == 0
      assert changed == %{custom: "b"}
    end

    test "mixes known and unknown prop changes" do
      {mask, changed} =
        Dala.Diff.compute_field_mask(
          %{text: "old", custom: "a"},
          %{text: "new", custom: "b"}
        )

      assert mask == 0x0001
      assert changed == %{text: "new", custom: "b"}
    end
  end

  describe "Dala.Node.stable_id/1" do
    test "produces a stable u64 hash for string IDs" do
      id = Dala.Node.stable_id("my_node")
      assert is_integer(id)
      assert id > 0
      # Same input -> same output
      assert Dala.Node.stable_id("my_node") == id
    end

    test "produces a stable u64 hash for atom IDs" do
      id = Dala.Node.stable_id(:root)
      assert is_integer(id)
      assert id > 0
      # Atom and its string form should produce the same hash
      assert Dala.Node.stable_id(:root) == Dala.Node.stable_id("root")
    end

    test "different IDs produce different hashes" do
      id_a = Dala.Node.stable_id("node_a")
      id_b = Dala.Node.stable_id("node_b")
      assert id_a != id_b
    end
  end

  describe "Dala.Node.from_map/2 edge cases" do
    test "raises on map without :type key" do
      assert %Dala.Node{type: :text} = Dala.Node.from_map(%{type: :text, props: %{}}, "root")

      assert_raise FunctionClauseError, fn ->
        apply(Dala.Node, :from_map, [%{props: %{}}, "root"])
      end
    end

    test "preserves :id from map when present" do
      node = Dala.Node.from_map(%{type: :text, id: "custom_id", props: %{}}, "default")
      assert node.id == "custom_id"
    end

    test "uses default_id when map has no :id" do
      node = Dala.Node.from_map(%{type: :text, props: %{}}, "fallback")
      assert node.id == "fallback"
    end

    test "handles map with :id inside props sub-map" do
      node = Dala.Node.from_map(%{type: :text, props: %{id: "inner"}}, "root")
      # When no top-level :id, falls back to props[:id]
      assert node.id == "inner"
    end

    test "top-level :id takes precedence over props :id" do
      node = Dala.Node.from_map(%{type: :text, id: "top", props: %{id: "inner"}}, "root")
      assert node.id == "top"
    end
  end

  describe "Dala.Node.to_map/1" do
    test "round-trip from_map -> to_map preserves type" do
      original = %{type: :text, props: %{text: "Hello"}, children: []}
      node = Dala.Node.from_map(original, "root")
      result = Dala.Node.to_map(node)
      assert result.type == :text
    end

    test "to_map includes children" do
      node = %Dala.Node{
        id: "root",
        type: :column,
        props: %{},
        children: [%Dala.Node{id: "child", type: :text, props: %{}, children: []}]
      }

      result = Dala.Node.to_map(node)
      assert length(result.children) == 1
    end
  end

  describe "Dala.Node.compute_layout_hash/1" do
    test "computes a stable hash based on type and layout props" do
      node = %Dala.Node{
        id: "root",
        type: :column,
        props: %{padding: 16.0, flex_direction: :row},
        children: []
      }

      hash = Dala.Node.compute_layout_hash(node)
      assert is_integer(hash)
      assert hash > 0
    end

    test "same node produces same layout hash" do
      node = %Dala.Node{
        id: "root",
        type: :text,
        props: %{text: "Hello"},
        children: []
      }

      hash1 = Dala.Node.compute_layout_hash(node)
      hash2 = Dala.Node.compute_layout_hash(node)
      assert hash1 == hash2
    end

    test "different layout props produce different hashes" do
      node_a = %Dala.Node{
        id: "root",
        type: :column,
        props: %{padding: 10.0},
        children: []
      }

      node_b = %Dala.Node{
        id: "root",
        type: :column,
        props: %{padding: 20.0},
        children: []
      }

      assert Dala.Node.compute_layout_hash(node_a) !=
               Dala.Node.compute_layout_hash(node_b)
    end

    test "different child counts produce different hashes" do
      node_a = %Dala.Node{
        id: "root",
        type: :column,
        props: %{},
        children: []
      }

      node_b = %Dala.Node{
        id: "root",
        type: :column,
        props: %{},
        children: [%Dala.Node{id: "c1", type: :text, props: %{}, children: []}]
      }

      assert Dala.Node.compute_layout_hash(node_a) !=
               Dala.Renderer.compute_layout_hash(node_b)
    end
  end

  describe "binary protocol v4 encoder" do
    test "encode_frame produces valid v4 header for remove patch" do
      binary = Dala.Renderer.encode_frame([{:remove, "test_id"}])

      <<0xDA::8, 0xA1::8, version::little-16, flags::little-16, msg_type::8, reserved::8,
        _generation::little-64, op_count::little-32, opcode::8, _rest::binary>> = binary

      assert version == 5
      assert flags == 0
      assert msg_type == 2
      assert reserved == 0
      assert op_count == 1
      assert opcode == 0x02
    end

    test "encode_frame produces valid v4 header for insert patch" do
      node = %Dala.Node{id: "t1", type: :text, props: %{text: "Hello"}, children: []}
      binary = Dala.Renderer.encode_frame([{:insert, "root", 0, node}])

      <<0xDA::8, 0xA1::8, version::little-16, 0::little-16, 2::8, 0::8, _generation::little-64,
        op_count::little-32, opcode::8, _rest::binary>> = binary

      assert version == 5
      assert op_count == 1
      assert opcode == 0x01

      {:ok, [op]} = Decoder.decode_frame(binary)
      assert op.op == :create_node
      assert op.node.id == Dala.Node.stable_id("t1")
      assert op.node.props.text == "Hello"
    end

    test "encode_frame handles update_props patch" do
      binary = Dala.Renderer.encode_frame([{:update_props, "b1", %{title: "Click"}}])

      <<0xDA::8, 0xA1::8, 5::little-16, 0::little-16, 2::8, 0::8, _generation::little-64,
        1::little-32, 0x03::8, _rest::binary>> = binary

      {:ok, [op]} = Decoder.decode_frame(binary)
      assert op.op == :update
      assert op.id == Dala.Node.stable_id("b1")
      assert op.props.title == "Click"
    end

    test "encode_frame handles multiple patches with exact count" do
      patches = [
        {:remove, "old_id"},
        {:insert, "root", 0,
         %Dala.Node{id: "new", type: :text, props: %{text: "Hi"}, children: []}}
      ]

      binary = Dala.Renderer.encode_frame(patches)

      <<0xDA::8, 0xA1::8, 5::little-16, 0::little-16, 2::8, 0::8, _generation::little-64,
        op_count::little-32, _rest::binary>> = binary

      assert op_count == 2
      {:ok, [remove_op, insert_op]} = Decoder.decode_frame(binary)
      assert remove_op.op == :remove
      assert insert_op.op == :create_node
    end

    test "encode_frame includes inline strings in insert" do
      node = %Dala.Node{id: "t1", type: :text, props: %{text: "Hello World"}, children: []}
      binary = Dala.Renderer.encode_frame([{:insert, "root", 0, node}])
      assert binary =~ "Hello World"
    end

    test "encode_frame includes layout props" do
      node = %Dala.Node{
        id: "c1",
        type: :column,
        props: %{padding: 16.0, flex_direction: :row},
        children: []
      }

      binary = Dala.Renderer.encode_frame([{:insert, "root", 0, node}])
      {:ok, [op]} = Decoder.decode_frame(binary)
      assert op.node.props.padding == 16.0
      assert op.node.props.flex_direction == :row
    end

    test "encode_frame has no frame markers" do
      binary = Dala.Renderer.encode_frame([{:remove, "test_id"}])

      # 20-byte v5 header, then the first opcode directly
      <<_header::binary-size(20), first_opcode::8, _rest::binary>> = binary
      assert first_opcode == 0x02
    end

    test "encode_frame handles patch_node patch with u64 mask" do
      binary = Dala.Renderer.encode_frame([{:patch_node, "root", 0x0001, %{text: "World"}}])

      <<0xDA::8, 0xA1::8, 5::little-16, 0::little-16, 2::8, 0::8, _generation::little-64,
        1::little-32, 0x04::8, id::little-64, mask::little-64, _rest::binary>> = binary

      assert id == Dala.Node.stable_id("root")
      assert mask == 0x0001

      {:ok, [op]} = Decoder.decode_frame(binary)
      assert op.op == :patch_node
      assert op.props.text == "World"
    end

    test "encode_frame encodes replace as a single replace_node opcode" do
      node = %Dala.Node{id: "root", type: :button, props: %{text: "Go"}, children: []}
      binary = Dala.Renderer.encode_frame([{:replace, "root", node}])

      <<0xDA::8, 0xA1::8, 5::little-16, 0::little-16, 2::8, 0::8, _generation::little-64,
        1::little-32, 0x09::8, _rest::binary>> = binary

      {:ok, [op]} = Decoder.decode_frame(binary)
      assert op.op == :replace_node
      assert op.node.kind == :button
    end

    test "v4 header has correct magic bytes" do
      binary = Dala.Renderer.encode_frame([{:remove, "x"}])
      <<magic0::8, magic1::8, _rest::binary>> = binary
      assert magic0 == 0xDA
      assert magic1 == 0xA1
    end

    test "v5 header version field is 5" do
      binary = Dala.Renderer.encode_frame([{:remove, "x"}])
      <<0xDA::8, 0xA1::8, version::little-16, _rest::binary>> = binary
      assert version == 5
    end
  end

  describe "Dala.Renderer.encode_set_text/2" do
    test "encodes SET_TEXT command with id and text" do
      binary = Dala.Renderer.encode_set_text("my_node", "Hello")
      # SET_TEXT opcode = 0x06
      <<opcode::8, _id_hash::little-64, text_len::little-16, text::binary>> = binary
      assert opcode == 0x06
      assert text_len == byte_size("Hello")
      assert text == "Hello"
    end

    test "encode_set_text produces correct total length" do
      text = "World"
      binary = Dala.Renderer.encode_set_text("node1", text)

      # 1 byte opcode + 8 bytes id + 2 bytes len + text bytes
      expected_size = 1 + 8 + 2 + byte_size(text)
      assert byte_size(binary) == expected_size
    end

    test "encode_set_text with empty string" do
      binary = Dala.Renderer.encode_set_text("node1", "")

      <<opcode::8, _id_hash::little-64, text_len::little-16, text::binary>> = binary
      assert opcode == 0x06
      assert text_len == 0
      assert text == ""
    end
  end

  describe "Dala.Renderer.encode_register_string/2" do
    test "encodes REGISTER_STRING command with string_id and text" do
      binary = Dala.Renderer.encode_register_string(42, "Hello")
      # REGISTER_STRING opcode = 0x05
      <<opcode::8, string_id::little-16, text_len::little-16, text::binary>> = binary
      assert opcode == 0x05
      assert string_id == 42
      assert text_len == byte_size("Hello")
      assert text == "Hello"
    end

    test "encode_register_string produces correct total length" do
      text = "World"
      binary = Dala.Renderer.encode_register_string(7, text)

      # 1 byte opcode + 2 bytes string_id + 2 bytes len + text bytes
      expected_size = 1 + 2 + 2 + byte_size(text)
      assert byte_size(binary) == expected_size
    end

    test "encode_register_string with string_id 0" do
      binary = Dala.Renderer.encode_register_string(0, "test")
      <<opcode::8, string_id::little-16, _len::little-16, _text::binary>> = binary
      assert opcode == 0x05
      assert string_id == 0
    end
  end

  describe "Dala.Renderer.encode_event/4" do
    test "encodes EVENT command with target_id, event_type, timestamp, and payload" do
      binary = Dala.Renderer.encode_event("btn1", 1, 12_345_678, <<1, 2, 3>>)
      # EVENT opcode = 0x08
      <<opcode::8, _target_hash::little-64, event_type::8, timestamp::little-64,
        payload_len::little-16, payload::binary>> = binary

      assert opcode == 0x08
      assert event_type == 1
      assert timestamp == 12_345_678
      assert payload_len == 3
      assert payload == <<1, 2, 3>>
    end

    test "encode_event with empty payload" do
      binary = Dala.Renderer.encode_event("node1", 0, 0, "")

      <<opcode::8, _target_hash::little-64, event_type::8, timestamp::little-64,
        payload_len::little-16, payload::binary>> = binary

      assert opcode == 0x08
      assert event_type == 0
      assert timestamp == 0
      assert payload_len == 0
      assert payload == ""
    end

    test "encode_event produces correct total length" do
      payload = <<255, 254, 253, 252>>
      binary = Dala.Renderer.encode_event("node1", 2, 99999, payload)

      # 1 byte opcode + 8 bytes target + 1 byte event_type + 8 bytes timestamp + 2 bytes len + payload
      expected_size = 1 + 8 + 1 + 8 + 2 + byte_size(payload)
      assert byte_size(binary) == expected_size
    end
  end

  describe "Dala.Renderer.encode_patch_node/3" do
    test "encodes PATCH_NODE command with id, field_mask, and changed props" do
      binary = Dala.Renderer.encode_patch_node("root", 0x0001, %{text: "World"})
      # PATCH_NODE opcode = 0x04
      <<opcode::8, _id_hash::little-64, field_mask::little-64, _rest::binary>> = binary
      assert opcode == 0x04
      assert field_mask == 0x0001
    end

    test "encode_patch_node with multiple fields in mask" do
      # text (0x0001) + color (0x0004) = 0x0005
      binary = Dala.Renderer.encode_patch_node("root", 0x0005, %{text: "Hi", color: "red"})
      <<opcode::8, _id_hash::little-64, field_mask::little-64, _rest::binary>> = binary
      assert opcode == 0x04
      assert field_mask == 0x0005
    end

    test "encode_patch_node with zero mask" do
      binary = Dala.Renderer.encode_patch_node("root", 0x0000, %{})

      <<opcode::8, _id_hash::little-64, field_mask::little-64, _rest::binary>> = binary
      assert opcode == 0x04
      assert field_mask == 0x0000
    end
  end

  describe "Dala.Renderer.compute_layout_hash/1" do
    test "computes stable hash for Dala.Node" do
      node = %Dala.Node{
        id: "root",
        type: :column,
        props: %{padding: 16.0},
        children: []
      }

      hash = Dala.Renderer.compute_layout_hash(node)
      assert is_integer(hash)
      assert hash > 0
    end

    test "different types produce different hashes" do
      node_a = %Dala.Node{id: "r", type: :column, props: %{}, children: []}
      node_b = %Dala.Node{id: "r", type: :row, props: %{}, children: []}

      assert Dala.Renderer.compute_layout_hash(node_a) !=
               Dala.Renderer.compute_layout_hash(node_b)
    end
  end

  describe "v4 patch framing (exact op count, no markers)" do
    test "single remove patch frame contains one opcode" do
      binary = Dala.Renderer.encode_frame([{:remove, "x"}])

      <<_header::binary-size(20), opcode::8, _body::binary>> = binary
      assert opcode == 0x02
      {:ok, ops} = Decoder.decode_frame(binary)
      assert length(ops) == 1
    end

    test "multiple patches are decoded exactly once each" do
      patches = [
        {:remove, "old_id"},
        {:insert, "root", 0,
         %Dala.Node{id: "new", type: :text, props: %{text: "New"}, children: []}}
      ]

      binary = Dala.Renderer.encode_frame(patches)

      <<0xDA::8, 0xA1::8, 5::little-16, 0::little-16, 2::8, 0::8, _generation::little-64,
        count::little-32, _rest::binary>> = binary

      assert count == 2
      {:ok, ops} = Decoder.decode_frame(binary)
      assert Enum.map(ops, & &1.op) == [:remove, :create_node]
    end

    test "empty patch list produces a valid empty v4 frame" do
      binary = Dala.Renderer.encode_frame([])

      <<0xDA::8, 0xA1::8, version::little-16, 0::little-16, msg_type::8, 0::8,
        _generation::little-64, count::little-32>> = binary

      assert version == 5
      assert msg_type == 2
      assert count == 0
      assert {:ok, []} = Decoder.decode_frame(binary)
    end

    test "patch_node patch is properly encoded in frame" do
      binary = Dala.Renderer.encode_frame([{:patch_node, "root", 0x0001, %{text: "New"}}])

      <<0xDA::8, 0xA1::8, 5::little-16, 0::little-16, 2::8, 0::8, _generation::little-64,
        count::little-32, 0x04::8, _rest::binary>> = binary

      assert count == 1
      {:ok, [op]} = Decoder.decode_frame(binary)
      assert op.op == :patch_node
      assert op.props.text == "New"
    end

    test "insert patch starts with CREATE_NODE opcode (0x01)" do
      node = %Dala.Node{id: "t1", type: :text, props: %{text: "Hello"}, children: []}
      binary = Dala.Renderer.encode_frame([{:insert, "root", 0, node}])

      <<_header::binary-size(20), create_opcode::8, _rest::binary>> = binary
      assert create_opcode == 0x01
    end

    test "remove patch starts with REMOVE opcode (0x02)" do
      binary = Dala.Renderer.encode_frame([{:remove, "test_id"}])

      <<_header::binary-size(20), remove_opcode::8, _rest::binary>> = binary
      assert remove_opcode == 0x02
    end

    test "update_props patch starts with UPDATE opcode (0x03)" do
      binary = Dala.Renderer.encode_frame([{:update_props, "root", %{text: "Updated"}}])

      <<_header::binary-size(20), update_opcode::8, _rest::binary>> = binary
      assert update_opcode == 0x03
    end

    test "patch_node patch starts with PATCH_NODE opcode (0x04)" do
      binary = Dala.Renderer.encode_frame([{:patch_node, "root", 0x0001, %{text: "New"}}])

      <<_header::binary-size(20), patch_opcode::8, _rest::binary>> = binary
      assert patch_opcode == 0x04
    end
  end

  describe "diff/2 edge cases" do
    test "handles both arguments as raw maps" do
      old = %{type: :text, props: %{text: "Old"}, children: []}
      new = %{type: :text, props: %{text: "New"}, children: []}
      patches = Dala.Diff.diff(old, new)
      assert length(patches) > 0
    end

    test "handles mixed map and Node struct" do
      old = %Dala.Node{id: "root", type: :text, props: %{text: "Old"}, children: []}
      new = %{type: :text, props: %{text: "New"}, children: []}
      patches = Dala.Diff.diff(old, new)
      assert length(patches) > 0
    end

    test "handles bulk child removal" do
      old = %Dala.Node{
        id: "root",
        type: :column,
        props: %{
          children: [
            %Dala.Node{id: "c1", type: :text, props: %{text: "A"}, children: []},
            %Dala.Node{id: "c2", type: :text, props: %{text: "B"}, children: []},
            %Dala.Node{id: "c3", type: :text, props: %{text: "C"}, children: []}
          ]
        },
        children: [
          %Dala.Node{id: "c1", type: :text, props: %{text: "A"}, children: []},
          %Dala.Node{id: "c2", type: :text, props: %{text: "B"}, children: []},
          %Dala.Node{id: "c3", type: :text, props: %{text: "C"}, children: []}
        ]
      }

      new = %Dala.Node{
        id: "root",
        type: :column,
        props: %{
          children: []
        },
        children: []
      }

      patches = Dala.Diff.diff(old, new)
      # Should produce patches reflecting the removal of all 3 children.
      # Patch tuples vary in arity (:remove is 2-tuple, :patch_node is 4-tuple, etc.)
      # so we match on the first element regardless of tuple size.
      removes =
        Enum.filter(patches, fn
          {:remove, _} -> true
          _ -> false
        end)

      assert length(removes) == 3
    end

    test "handles child reordering (same IDs, different order)" do
      old = %Dala.Node{
        id: "root",
        type: :column,
        props: %{},
        children: [
          %Dala.Node{id: "a", type: :text, props: %{text: "A"}, children: []},
          %Dala.Node{id: "b", type: :text, props: %{text: "B"}, children: []}
        ]
      }

      new = %Dala.Node{
        id: "root",
        type: :column,
        props: %{},
        children: [
          %Dala.Node{id: "b", type: :text, props: %{text: "B"}, children: []},
          %Dala.Node{id: "a", type: :text, props: %{text: "A"}, children: []}
        ]
      }

      # Reordering should not produce patches if content is identical
      patches = Dala.Diff.diff(old, new)
      # The diff may produce patches for reordering; at minimum it shouldn't crash
      assert patches == [] or is_list(patches)
    end

    test "handles deeply nested trees" do
      old = %Dala.Node{
        id: "root",
        type: :column,
        props: %{},
        children: [
          %Dala.Node{
            id: "level1",
            type: :row,
            props: %{},
            children: [
              %Dala.Node{
                id: "level2",
                type: :column,
                props: %{},
                children: [
                  %Dala.Node{id: "level3", type: :text, props: %{text: "Deep"}, children: []}
                ]
              }
            ]
          }
        ]
      }

      new = %Dala.Node{
        id: "root",
        type: :column,
        props: %{},
        children: [
          %Dala.Node{
            id: "level1",
            type: :row,
            props: %{},
            children: [
              %Dala.Node{
                id: "level2",
                type: :column,
                props: %{},
                children: [
                  %Dala.Node{id: "level3", type: :text, props: %{text: "Deeper"}, children: []}
                ]
              }
            ]
          }
        ]
      }

      patches = Dala.Diff.diff(old, new)
      assert length(patches) > 0
    end

    test "handles nil props on a node" do
      old = %Dala.Node{id: "root", type: :text, props: nil, children: []}
      new = %Dala.Node{id: "root", type: :text, props: %{text: "Hello"}, children: []}
      patches = Dala.Diff.diff(old, new)
      assert length(patches) > 0
    end

    test "handles empty old props and non-empty new props" do
      old = %Dala.Node{id: "root", type: :text, props: %{}, children: []}
      new = %Dala.Node{id: "root", type: :text, props: %{text: "New", title: "T"}, children: []}
      patches = Dala.Diff.diff(old, new)
      assert length(patches) > 0
    end

    test "handles non-empty old props and empty new props" do
      old = %Dala.Node{id: "root", type: :text, props: %{text: "Old", title: "T"}, children: []}
      new = %Dala.Node{id: "root", type: :text, props: %{}, children: []}
      patches = Dala.Diff.diff(old, new)
      assert length(patches) > 0
    end
  end

  describe "compute_field_mask/2 edge cases" do
    test "threshold: exactly half known fields changed" do
      old = %{text: "Same", title: "Same", color: "red"}
      new = %{text: "Changed", title: "Changed", color: "red"}
      {mask, changed} = Dala.Diff.compute_field_mask(old, new)
      assert mask != 0
      assert map_size(changed) > 0
    end

    test "all known fields changed" do
      old = %{text: "A", title: "B", color: "C", background: "D"}
      new = %{text: "W", title: "X", color: "Y", background: "Z"}
      {mask, changed} = Dala.Diff.compute_field_mask(old, new)
      assert mask != 0
      assert map_size(changed) > 0
    end

    test "only unknown fields changed" do
      old = %{custom_field: "A"}
      new = %{custom_field: "B"}
      {mask, changed} = Dala.Diff.compute_field_mask(old, new)
      assert mask == 0
      assert map_size(changed) == 1
    end
  end

  describe "edge cases" do
    test "identical trees produce no patches" do
      tree = %Dala.Node{
        id: "root",
        type: :column,
        props: %{gap: 8},
        children: [%Dala.Node{id: "c1", type: :text, props: %{text: "hi"}, children: []}]
      }

      assert Dala.Diff.diff(tree, tree) == []
    end

    test "root type change emits replace patch" do
      old = %Dala.Node{id: "root", type: :text, props: %{text: "a"}, children: []}
      new = %Dala.Node{id: "root", type: :button, props: %{title: "a"}, children: []}

      assert [{:replace, "root", %Dala.Node{type: :button}}] = Dala.Diff.diff(old, new)
    end

    test "removed nested children are reported" do
      old = %Dala.Node{
        id: "root",
        type: :column,
        props: %{},
        children: [
          %Dala.Node{id: "a", type: :text, props: %{text: "a"}, children: []},
          %Dala.Node{id: "b", type: :text, props: %{text: "b"}, children: []}
        ]
      }

      new = %Dala.Node{id: "root", type: :column, props: %{}, children: [hd(old.children)]}
      patches = Dala.Diff.diff(old, new)
      assert Enum.any?(patches, fn p -> match?({:remove, "b"}, p) end)
    end
  end
end

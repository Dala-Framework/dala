defmodule Dala.Protocol.GuideTest do
  use ExUnit.Case, async: true

  alias Dala.Protocol.Schema
  alias Dala.Ui.Renderer.{Decoder, Protocol}

  @guide "guides/binary_protocol.md"

  test "protocol guide tables match generated constants" do
    guide = File.read!(@guide)
    schema = Schema.load!()

    assert guide =~ "20 bytes"
    assert guide =~ "version=5"
    assert guide =~ "Version 5 is the only supported wire format"
    assert guide =~ "render_gen"

    for kind <- schema["node_kinds"] do
      assert guide =~ "| #{kind["id"]} | #{kind["name"]}",
             "guide missing node kind #{kind["id"]} #{kind["name"]}"
    end

    for tag <- schema["property_tags"], tag["tag"] <= 64 do
      assert guide =~ "| #{tag["tag"]} | #{tag["name"]}",
             "guide missing property tag #{tag["tag"]} #{tag["name"]}"

      if tag["type"] == "scalar" do
        assert guide =~
                 "| #{tag["tag"]} | #{tag["name"]} (alias selected_value) | scalar envelope"
      end
    end

    for {type, marker} <- schema["scalar_markers"] do
      hex =
        "0x" <> (marker |> Integer.to_string(16) |> String.pad_leading(2, "0") |> String.upcase())

      assert guide =~ "| #{hex} | #{type} |", "guide missing scalar marker #{type}=#{hex}"
      assert Protocol.scalar_marker(String.to_atom(type)) == marker
      assert Protocol.scalar_type(marker) == String.to_atom(type)
    end

    for kind <- schema["event_kinds"] do
      assert guide =~ "| #{kind["id"]} | #{kind["name"]}",
             "guide missing event kind #{kind["id"]} #{kind["name"]}"
    end

    for tag <- schema["property_tags"], tag["tag"] > 64 do
      assert guide =~ "| #{tag["tag"]} | #{tag["name"]}"
    end

    for {name, value} <- Protocol.opcodes() do
      expected =
        "| 0x" <>
          (value |> Integer.to_string(16) |> String.pad_leading(2, "0") |> String.upcase())

      assert guide =~ expected, "guide missing opcode #{name}=#{expected}"
      assert guide =~ "| #{name} |", "guide missing opcode name #{name}"
    end

    assert guide =~ "0x00"
    assert guide =~ "reserved"
    assert guide =~ "0xFF"
    assert guide =~ "64-bit field mask"
  end

  test "render engine guide and AGENTS notes describe v5 dispatch and fallback" do
    schema = Schema.load!()
    assert schema["version"] == Protocol.version()
    render_guide = File.read!("guides/render_engine.md")
    agents = File.read!("AGENTS.md")

    for doc <- [render_guide, agents] do
      assert doc =~ "binary protocol v5" or doc =~ "Binary Protocol v5" or doc =~ "protocol v5"
      assert doc =~ "msg_type"
      assert doc =~ "apply_patches"
      assert doc =~ "fallback"
      assert doc =~ "mix dala.deploy --native"
      refute doc =~ "u16 version][u16 flags][u64 node_count"
      refute doc =~ "u16 patch_count] + opcodes"
    end
  end

  test "guide example decodes with the Elixir v5 decoder" do
    guide = File.read!(@guide)

    [_, hex] = Regex.run(~r/\n([0-9a-f]{48,})\n/, guide)
    binary = Base.decode16!(hex, case: :lower)

    assert {:ok, state} = Decoder.decode_tree(binary)
    assert map_size(state.nodes) == 1
    assert state.generation == 1
    node = Map.fetch!(state.nodes, state.root_id)
    assert node.kind == :text
    assert node.props == %{text: "Hi"}
    assert node.events == []
  end
end

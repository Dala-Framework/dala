defmodule Dala.Protocol.SchemaTest do
  use ExUnit.Case, async: true
  import Bitwise

  alias Dala.Protocol.Schema
  alias Dala.Ui.Component
  alias Dala.Ui.Renderer.Protocol

  test "schema is valid and exposes version 5 protocol basics" do
    schema = Schema.load!()

    assert schema["version"] == 5
    assert schema["magic"] == [0xDA, 0xA1]
    assert schema["header"]["size_bytes"] == 20
    assert Protocol.version() == 5
    assert Protocol.header_size() == 20
    assert Protocol.magic_bin() == <<0xDA, 0xA1>>
    assert Protocol.event_kind(:tap) == 0
    assert Protocol.byte_to_event_kind(0) == :tap
    assert length(Protocol.event_kind_order()) == length(schema["event_kinds"])
  end

  test "every component catalog entry has exactly one stable node kind" do
    schema = Schema.load!()
    kind_ids = Schema.kind_ids(schema)
    catalog_names = Component.all() |> Enum.map(fn {name, _} -> Atom.to_string(name) end)

    assert Enum.sort(Map.keys(kind_ids)) == Enum.sort(catalog_names)

    for {name, _component} <- Component.all() do
      name_string = Atom.to_string(name)
      assert Map.has_key?(kind_ids, name_string)
      assert Protocol.kind_to_byte(name) == kind_ids[name_string]
      assert Protocol.byte_to_kind(kind_ids[name_string]) == name
    end

    assert Protocol.kind_order() |> Enum.map(&Atom.to_string/1) ==
             schema["node_kinds"] |> Enum.sort_by(& &1["id"]) |> Enum.map(& &1["name"])
  end

  test "property tags are unique, typed, and aliases resolve" do
    schema = Schema.load!()
    tags = schema["property_tags"]
    tag_numbers = Enum.map(tags, & &1["tag"])

    assert length(tag_numbers) == length(Enum.uniq(tag_numbers))

    for tag <- tags do
      assert Protocol.property_type(tag["tag"]) == tag["type"]
      assert Protocol.tag_to_property(tag["tag"]) == String.to_atom(tag["name"])
      assert Protocol.property_to_tag(String.to_atom(tag["name"])) == tag["tag"]

      for alias_name <- tag["aliases"] || [] do
        assert Protocol.property_to_tag(String.to_atom(alias_name)) == tag["tag"]
      end
    end

    assert Protocol.field_mask_bit(:text) == 1
    assert Protocol.field_mask_bit(:options) == 1 <<< 25
  end

  test "reference options encode anchors into hashed bitmaps" do
    schema = Schema.load!()
    bits = Schema.field_mask_bits(schema)
    tag_map = Schema.property_tags(schema)

    for {name, bit} <- bits do
      tag = Map.fetch!(tag_map, name)
      assert bit == 1 <<< (tag - 1)
    end
  end
end

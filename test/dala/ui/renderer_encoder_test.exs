defmodule Dala.Ui.Renderer.EncoderTest do
  use ExUnit.Case, async: true

  alias Dala.Ui.{Component, Renderer}

  test "encoder maps every registered component kind to a byte" do
    for {name, _comp} <- Component.all() do
      node = %Dala.Node{id: "n-#{name}", type: name, props: %{}, children: []}

      binary = Renderer.encode_tree(node)
      assert is_binary(binary)
      <<0xDA, 0xA1, 3::little-16, _flags::little-16, 1::little-64, _rest::binary>> = binary
    end
  end

  test "new component types encode with stable appended kind bytes" do
    # Stable append order after legacy 53 components.
    expected = %{
      dropdown_select: 53,
      link: 54,
      pager: 55,
      rich_text: 56,
      swipe_actions: 57
    }

    for {type, kind} <- expected do
      node = %Dala.Node{id: "n-#{type}", type: type, props: %{}, children: []}

      binary = Renderer.encode_tree(node)

      # header: magic(2) + version(2) + flags(2) + node_count(8) = 14 bytes
      # node: id(8) + kind(1) + ...
      <<_header::binary-size(14), _id::little-64, got_kind::8, _rest::binary>> = binary
      assert got_kind == kind, "expected #{type} kind #{kind}, got #{got_kind}"
    end
  end
end

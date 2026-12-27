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

  test "encoder encodes new component props and event handles" do
    node = %Dala.Node{
      id: "dd",
      type: :dropdown_select,
      props: %{
        label: "Pick one",
        value: "one",
        options: [%{"label" => "One", "value" => "one"}],
        on_change: 42,
        disabled: true
      },
      children: []
    }

    binary = Renderer.encode_tree(node)
    <<_header::binary-size(14), _id::little-64, 53::8, field_count::8, rest::binary>> = binary
    props = decode_props(rest, field_count)

    assert props[18] == "Pick one"
    assert props[25] == "one"
    assert props[21] == true
    assert props[15] == 42
    assert is_binary(props[26])
    assert props[26] =~ "One"
  end

  defp decode_props(bin, 0), do: {%{}, bin} |> elem(0)
  defp decode_props(bin, count), do: do_decode_props(bin, count, %{})

  defp do_decode_props(_bin, 0, acc), do: acc

  defp do_decode_props(<<tag::8, rest::binary>>, n, acc) do
    case tag do
      t when t in [1, 2, 3, 4, 18, 19, 20, 25, 26, 27, 28, 29] ->
        <<len::little-16, val::binary-size(len), tail::binary>> = rest
        do_decode_props(tail, n - 1, Map.put(acc, t, val))

      t when t in [5, 15, 16, 17] ->
        <<val::little-64, tail::binary>> = rest
        do_decode_props(tail, n - 1, Map.put(acc, t, val))

      t when t in [6, 7, 8, 9, 13, 14] ->
        <<val::float-little-32, tail::binary>> = rest
        do_decode_props(tail, n - 1, Map.put(acc, t, val))

      t when t in [10, 11, 12, 21, 22, 23] ->
        <<val::8, tail::binary>> = rest
        v = if t in [21, 22, 23], do: val == 1, else: val
        do_decode_props(tail, n - 1, Map.put(acc, t, v))

      24 ->
        <<val::little-signed-32, tail::binary>> = rest
        do_decode_props(tail, n - 1, Map.put(acc, 24, val))

      _ ->
        acc
    end
  end
end

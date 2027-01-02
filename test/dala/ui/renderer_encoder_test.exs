defmodule Dala.Ui.Renderer.EncoderTest do
  use ExUnit.Case, async: true

  alias Dala.Ui.{Component, Renderer}
  alias Dala.Ui.Renderer.{Decoder, Protocol}

  defmodule MockTapNIF do
    def reset, do: Process.delete(__MODULE__)

    def register_tap(_target) do
      next = Process.get(__MODULE__, 0)
      Process.put(__MODULE__, next + 1)
      next
    end

    def calls, do: Process.get(__MODULE__, [])
  end

  test "encoder maps every registered component kind to a byte" do
    for {name, _comp} <- Component.all() do
      node = %Dala.Node{id: "n-#{name}", type: name, props: %{}, children: []}

      binary = Renderer.encode_tree(node)
      assert byte_size(binary) > 20

      <<0xDA, 0xA1, version::little-16, flags::little-16, msg_type::8, reserved::8,
        generation::little-64, node_count::little-32, _rest::binary>> = binary

      assert version == 5
      assert flags == 0
      assert msg_type == 1
      assert reserved == 0
      assert generation == 1
      assert node_count == 1

      {:ok, state} = Decoder.decode_tree(binary)
      assert Map.fetch!(state.nodes, state.root_id).kind == name
    end
  end

  test "new component types encode with stable appended kind bytes" do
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

      <<_header::binary-size(20), _id::little-64, got_kind::8, _rest::binary>> = binary
      assert got_kind == kind, "expected #{type} kind #{kind}, got #{got_kind}"
      assert Protocol.kind_to_byte(type) == kind
    end
  end

  test "encoder encodes extended props as self-delimiting TLV entries" do
    node = %Dala.Node{
      id: "dd",
      type: :dropdown_select,
      props: %{
        label: "Pick one",
        value: "one",
        options: [%{"label" => "One", "value" => "one"}],
        disabled: true
      },
      children: [],
      events: [{:change, 42}]
    }

    binary = Renderer.encode_tree(node)

    <<_header::binary-size(20), _id::little-64, 53::8, _layout_hash::little-64,
      prop_count::little-16, rest::binary>> = binary

    assert prop_count == 4
    entries = decode_tlvs(rest, prop_count)
    assert Enum.map(entries, &elem(&1, 0)) |> Enum.sort() == [18, 21, 25, 26]
    assert entries[18] == "Pick one"
    assert entries[21] == <<1>>
    assert entries[25] == <<1, "one">>

    {:ok, state} = Decoder.decode_tree(binary)
    decoded = Map.fetch!(state.nodes, state.root_id)
    props = decoded.props

    assert props.label == "Pick one"
    assert props.value == "one"
    assert props.disabled == true
    assert props.options == [%{"label" => "One", "value" => "one"}]
    assert decoded.events == [{:change, 42}]
  end

  test "full tree node_count includes deep descendants" do
    tree =
      %Dala.Node{
        id: "root",
        type: :column,
        props: %{},
        children: [
          %Dala.Node{
            id: "row",
            type: :row,
            props: %{},
            children: [
              %Dala.Node{
                id: "box",
                type: :box,
                props: %{},
                children: [
                  %Dala.Node{id: "leaf", type: :text, props: %{text: "Deep"}, children: []}
                ]
              }
            ]
          },
          %Dala.Node{id: "second", type: :text, props: %{text: "Two"}, children: []}
        ]
      }

    binary = Renderer.encode_tree(tree)

    <<0xDA, 0xA1, 5::little-16, _flags::little-16, 1::8, _reserved::8, _generation::little-64,
      node_count::little-32, _::binary>> = binary

    assert node_count == 5

    {:ok, state} = Decoder.decode_tree(binary)
    assert map_size(state.nodes) == 5
    root = Map.fetch!(state.nodes, state.root_id)
    assert length(root.children) == 2
    row = Enum.find(Map.values(state.nodes), &(&1.id != state.root_id and &1.kind == :row))
    assert row.parent == state.root_id
  end

  test "event bindings preserve recursive node_count and all handlers without NIF calls" do
    MockTapNIF.reset()

    tree = %Dala.Node{
      id: "root",
      type: :column,
      props: %{},
      children: [
        %Dala.Node{
          id: "c1",
          type: :button,
          props: %{text: "One"},
          children: [],
          events: [{:tap, 1}]
        },
        %Dala.Node{
          id: "c2",
          type: :box,
          props: %{},
          children: [
            %Dala.Node{
              id: "c2a",
              type: :toggle,
              props: %{},
              children: [],
              events: [{:change, 2}]
            }
          ]
        },
        %Dala.Node{
          id: "c3",
          type: :button,
          props: %{text: "Three"},
          children: [],
          events: [{:tap, 3}]
        }
      ]
    }

    {binary, taps} = Renderer.encode_tree_with_taps(tree, MockTapNIF, :android, %{})
    assert Enum.sort(taps) == [1, 2, 3]
    assert MockTapNIF.calls() == []

    <<0xDA, 0xA1, 5::little-16, 0::little-16, 1::8, 0::8, _generation::little-64,
      node_count::little-32, _::binary>> = binary

    assert node_count == 5

    {:ok, state} = Decoder.decode_tree(binary)
    assert map_size(state.nodes) == 5
    events = state.nodes |> Map.values() |> Enum.flat_map(& &1.events) |> Enum.sort()
    assert events == [{:change, 2}, {:tap, 1}, {:tap, 3}]
  end

  defp decode_tlvs(binary, count) do
    {entries, _rest} =
      Enum.reduce(1..count, {%{}, binary}, fn _, {acc, rest} ->
        <<tag::8, len::little-16, payload::binary-size(len), rest::binary>> = rest
        {Map.put(acc, tag, payload), rest}
      end)

    entries
  end
end

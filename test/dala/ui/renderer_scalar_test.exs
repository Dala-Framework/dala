defmodule Dala.Ui.Renderer.ScalarTest do
  use ExUnit.Case, async: true
  import Bitwise

  alias Dala.Protocol.Hash
  alias Dala.Ui.Renderer.{Decoder, EncodeError, Encoder, Protocol}

  describe "tag 25 scalar encoding and decoding" do
    test "round-trips every supported scalar type with its wire marker" do
      string = "héllo"

      cases = [
        {string, <<0x01, string::binary>>, :binary},
        {"", <<0x01>>, :binary},
        {true, <<0x02, 1>>, :boolean},
        {false, <<0x02, 0>>, :boolean},
        {0, <<0x03, 0::little-signed-64>>, :integer},
        {42, <<0x03, 42::little-signed-64>>, :integer},
        {-7, <<0x03, -7::little-signed-64>>, :integer},
        {-9_223_372_036_854_775_808, <<0x03, -9_223_372_036_854_775_808::little-signed-64>>,
         :integer},
        {9_223_372_036_854_775_807, <<0x03, 9_223_372_036_854_775_807::little-signed-64>>,
         :integer},
        {1.5, <<0x04, 1.5::float-little-64>>, :float},
        {-2.25, <<0x04, -2.25::float-little-64>>, :float}
      ]

      for {value, payload, expected_type} <- cases do
        binary = encode_value(value)
        assert scalar_tlv_payload(binary) == payload

        {:ok, state} = Decoder.decode_tree(binary)
        decoded = Map.fetch!(state.nodes, state.root_id).props.value

        assert decoded === value
        assert decoded_type(decoded) == expected_type
      end
    end

    test "selected_value alias encodes the same tag 25 scalar envelope" do
      node = %Dala.Node{
        id: "widget",
        type: :dropdown_select,
        props: %{selected_value: true},
        children: []
      }

      binary = Encoder.encode_tree(node)
      assert scalar_tlv_payload(binary) == <<0x02, 1>>

      {:ok, state} = Decoder.decode_tree(binary)
      node = Map.fetch!(state.nodes, state.root_id)
      assert node.props == %{value: true}
    end

    test "patch_node encodes and decodes tag 25 with field-mask bit 24" do
      mask = Protocol.field_mask_bit(:value)
      assert mask == 1 <<< 24
      assert Protocol.field_mask_bit(:selected_value) == mask

      frame =
        Encoder.encode_frame(
          [{:patch_node, "widget", mask, %{value: false}}],
          8
        )

      assert {:ok, [op]} = Decoder.decode_frame(frame)
      assert op.op == :patch_node
      assert op.mask == 1 <<< 24
      assert op.props == %{value: false}
      assert is_boolean(op.props.value)
    end

    test "patch_node rejects a missing tag 25 mask bit" do
      frame =
        Encoder.encode_frame(
          [{:patch_node, "widget", Protocol.field_mask_bit(:text), %{value: 1.0}}],
          8
        )

      assert {:error, {:protocol_error, {:field_mask_mismatch, _mask, expected}}} =
               Decoder.decode_frame(frame)

      assert (expected &&& 1 <<< 24) != 0
    end
  end

  describe "unsupported scalar values" do
    test "raise explicit EncodeError reasons for each unsupported value" do
      cases = [
        {nil, :nil_value},
        {:atom, :unsupported_type},
        {%{a: 1}, :unsupported_type},
        {[1, 2], :unsupported_type},
        {{1, 2}, :unsupported_type},
        {self(), :unsupported_type},
        {9_223_372_036_854_775_808, :integer_out_of_range},
        {-9_223_372_036_854_775_809, :integer_out_of_range},
        {<<0xFF>>, :invalid_utf8}
      ]

      for {value, reason} <- cases do
        error =
          assert_raise EncodeError, fn ->
            encode_value(value)
          end

        assert error.tag == 25
        assert error.value === value
        assert error.reason == reason
      end
    end

    test "raise explicit EncodeError for non-finite float bit patterns" do
      for bits <- [0x7FF0000000000000, 0x7FF8000000000000, 0xFFF0000000000000] do
        error =
          assert_raise EncodeError, fn ->
            Encoder.encode_scalar_float_bits(25, <<bits::big-64>>)
          end

        assert error.tag == 25
        assert error.reason == :non_finite_float
      end
    end

    test "patch encoders also reject unsupported scalar values" do
      assert_raise EncodeError, fn ->
        Encoder.encode_patch_node("widget", 1 <<< 24, %{value: nil})
      end

      assert_raise EncodeError, fn ->
        Encoder.encode_frame([{:update_props, "widget", %{value: [1]}}], 8)
      end
    end
  end

  describe "malformed tag 25 payloads" do
    test "decoder returns structured errors for malformed markers, widths, bools, UTF-8, and floats" do
      cases = [
        {<<>>, {:invalid_scalar_marker, 25, nil}},
        {<<0x7F, "x">>, {:invalid_scalar_marker, 25, 0x7F}},
        {<<0x02>>, {:invalid_scalar_width, 25, 0x02, 0}},
        {<<0x02, 0, 1>>, {:invalid_scalar_width, 25, 0x02, 2}},
        {<<0x02, 2>>, {:invalid_scalar_bool, 25, 2}},
        {<<0x03, 1, 2, 3>>, {:invalid_scalar_width, 25, 0x03, 3}},
        {<<0x03, 0::72>>, {:invalid_scalar_width, 25, 0x03, 9}},
        {<<0x04, 0::32>>, {:invalid_scalar_width, 25, 0x04, 4}},
        {<<0x01, 0xFF>>, {:invalid_utf8, 25}},
        {<<0x04, 0x7FF0000000000000::little-64>>, {:non_finite_float, 25}},
        {<<0x04, 0x7FF8000000000000::little-64>>, {:non_finite_float, 25}},
        {<<0x04, 0xFFF0000000000000::little-64>>, {:non_finite_float, 25}}
      ]

      for {payload, expected_reason} <- cases do
        binary = tree_with_scalar_payload(payload)

        assert {:error, {:protocol_error, reason}} = Decoder.decode_tree(binary)
        assert reason == expected_reason
      end
    end
  end

  defp encode_value(value) do
    Encoder.encode_tree(%Dala.Node{
      id: "widget",
      type: :dropdown_select,
      props: %{value: value},
      children: []
    })
  end

  defp scalar_tlv_payload(binary) do
    <<_header::binary-size(20), _id::little-64, _kind::8, _layout_hash::little-64,
      prop_count::little-16, rest::binary>> = binary

    entries =
      for _ <- 1..prop_count//1, reduce: {rest, %{}} do
        {acc, map} ->
          <<tag::8, len::little-16, payload::binary-size(len), acc::binary>> = acc
          {acc, Map.put(map, tag, payload)}
      end
      |> elem(1)

    Map.fetch!(entries, 25)
  end

  defp tree_with_scalar_payload(payload) do
    id = Dala.Node.stable_id("widget")
    kind = Protocol.kind_to_byte(:dropdown_select)
    layout_hash = Hash.layout_hash(:dropdown_select, %{}, [])

    <<0xDA, 0xA1, 5::little-16, 0::little-16, 1::8, 0::8, 7::little-64, 1::little-32,
      id::little-64, kind::8, layout_hash::little-64, 1::little-16, 25::8,
      byte_size(payload)::little-16, payload::binary, 0::little-16, 0::little-32>>
  end

  defp decoded_type(value) when is_binary(value), do: :binary
  defp decoded_type(value) when is_boolean(value), do: :boolean
  defp decoded_type(value) when is_integer(value), do: :integer
  defp decoded_type(value) when is_float(value), do: :float
end

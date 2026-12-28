defmodule Dala.Protocol.Hash do
  @moduledoc """
  Canonical protocol hashing helpers.

  `layout_hash/3` implements the v5 FNV-1a 64-bit layout hash defined in
  `priv/protocol/v5.json`. Elixir and Rust must produce identical values.
  """

  import Bitwise

  alias Dala.Ui.Renderer.Protocol

  @fnv_offset_basis 14_695_981_039_346_656_037
  @fnv_prime 1_099_511_628_211
  @u64_mask 0xFFFFFFFFFFFFFFFF

  @spec layout_hash(atom(), map(), list()) :: non_neg_integer()
  def layout_hash(type, props, children) when is_map(props) and is_list(children) do
    kind = if type == :lazy_list, do: :list, else: type
    kind_byte = Map.get(Protocol.kind_to_byte_map(), kind, 0)

    data =
      IO.iodata_to_binary([
        <<kind_byte::8>>,
        optional_f32(props, :width),
        optional_f32(props, :height),
        optional_f32(props, :padding),
        optional_f32(props, :flex_grow),
        <<flex_direction_byte(Map.get(props, :flex_direction))::8>>,
        <<justify_content_byte(Map.get(props, :justify_content))::8>>,
        <<align_items_byte(Map.get(props, :align_items))::8>>,
        <<length(children)::little-32>>
      ])

    fnv1a_64(data)
  end

  @spec fnv1a_64(binary()) :: non_neg_integer()
  def fnv1a_64(data) when is_binary(data) do
    for <<byte::8 <- data>>, reduce: @fnv_offset_basis do
      hash ->
        hash
        |> bxor(byte)
        |> Kernel.*(@fnv_prime)
        |> band(@u64_mask)
    end
  end

  defp optional_f32(props, key) do
    case Map.get(props, key) do
      value when is_number(value) ->
        try do
          f = value * 1.0
          <<1::8, f::float-little-32>>
        rescue
          _ -> <<0::8>>
        end

      _ ->
        <<0::8>>
    end
  end

  defp flex_direction_byte(value) when value in [:row, "row"], do: 1
  defp flex_direction_byte(_), do: 0

  defp justify_content_byte(:center), do: 1
  defp justify_content_byte(:end), do: 2
  defp justify_content_byte(:space_between), do: 3
  defp justify_content_byte(_), do: 0

  defp align_items_byte(:center), do: 1
  defp align_items_byte(:end), do: 2
  defp align_items_byte(:stretch), do: 3
  defp align_items_byte(_), do: 0
end

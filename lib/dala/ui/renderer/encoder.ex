defmodule Dala.Ui.Renderer.Encoder do
  @moduledoc false

  alias Dala.Ui.Renderer.Protocol
  alias Dala.Ui.Renderer.Tokens

  @prop_key_aliases %{
    text_color: :color,
    selected_value: :value,
    selected_page: :index
  }

  @event_keys [:on_tap, :on_change, :on_action, :on_dismiss]

  @event_key_aliases %{
    on_toggle: :on_change,
    on_select: :on_change,
    on_page_change: :on_change,
    on_tab_select: :on_change,
    on_press: :on_tap,
    on_long_press: :on_tap,
    on_double_tap: :on_tap,
    on_refresh: :on_tap,
    on_submit: :on_tap,
    on_remove: :on_tap,
    on_leading: :on_tap
  }

  @spec encode_tree(Dala.Node.t()) :: binary()
  def encode_tree(%Dala.Node{} = node) do
    {binary, node_count} = encode_node_record(node)

    IO.iodata_to_binary([
      header(:full_tree, node_count),
      binary
    ])
  end

  @spec encode_tree_with_taps(Dala.Node.t(), module(), atom(), map()) :: {binary(), list()}
  def encode_tree_with_taps(%Dala.Node{} = node, nif, platform, ctx) do
    {binary, node_count, taps} = encode_node_record_with_taps(node, nif, platform, ctx)

    {IO.iodata_to_binary([
       header(:full_tree, node_count),
       binary
     ]), taps}
  end

  @spec encode_frame([Dala.Diff.patch()]) :: binary()
  def encode_frame(patches) when is_list(patches) do
    ops = Enum.map(patches, &encode_patch/1)

    IO.iodata_to_binary([
      header(:patch_frame, length(patches)),
      ops
    ])
  end

  @spec encode_patch_node(String.t() | atom(), non_neg_integer(), map()) :: binary()
  def encode_patch_node(id, field_mask, changed_props)
      when is_integer(field_mask) and is_map(changed_props) do
    IO.iodata_to_binary([
      <<Protocol.opcode(:patch_node)::8, hash_id(id)::little-64, field_mask::little-64>>,
      encode_props(changed_props)
    ])
  end

  @spec encode_set_text(String.t() | atom(), binary()) :: binary()
  def encode_set_text(id, text) when is_binary(text) do
    IO.iodata_to_binary([
      <<Protocol.opcode(:set_text)::8, hash_id(id)::little-64, byte_size(text)::little-16>>,
      text
    ])
  end

  @spec encode_register_string(non_neg_integer(), binary()) :: binary()
  def encode_register_string(string_id, text) when is_integer(string_id) and is_binary(text) do
    IO.iodata_to_binary([
      <<Protocol.opcode(:register_string)::8, string_id::little-16, byte_size(text)::little-16>>,
      text
    ])
  end

  @spec encode_set_style(String.t() | atom(), map()) :: binary()
  def encode_set_style(id, props) when is_map(props) do
    IO.iodata_to_binary([
      <<Protocol.opcode(:set_style)::8, hash_id(id)::little-64>>,
      encode_props(props)
    ])
  end

  @spec encode_event(String.t() | atom(), non_neg_integer(), non_neg_integer(), binary()) ::
          binary()
  def encode_event(target_id, event_type, timestamp, payload) when is_binary(payload) do
    IO.iodata_to_binary([
      <<Protocol.opcode(:event)::8, hash_id(target_id)::little-64, event_type::8,
        timestamp::little-64, byte_size(payload)::little-16>>,
      payload
    ])
  end

  @spec compute_layout_hash(Dala.Node.t()) :: non_neg_integer()
  def compute_layout_hash(%Dala.Node{} = node) do
    Dala.Node.compute_layout_hash(node)
  end

  @spec hash_id(String.t() | atom()) :: non_neg_integer()
  def hash_id(id), do: Dala.Node.stable_id(id)

  defp header(msg_type, count) do
    <<Protocol.magic_byte_0()::8, Protocol.magic_byte_1()::8, Protocol.version()::little-16,
      0::little-16, Protocol.msg_type(msg_type)::8, 0::8, count::little-32>>
  end

  defp encode_node_record(%Dala.Node{id: id, type: type, props: props, children: children}) do
    node_id = hash_id(id)
    layout_hash = compute_layout_hash_of(type, props, children)

    {child_binaries, child_ids, child_total_count} =
      Enum.reduce(children, {[], [], 0}, fn child, {bins, ids, count} ->
        {bin, sub_count} = encode_node_record(child)
        {[bin | bins], [<<hash_id(child.id)::little-64>> | ids], count + sub_count}
      end)

    record = [
      <<node_id::little-64, kind_to_byte(type)::8, layout_hash::little-64>>,
      encode_props(props),
      <<length(children)::little-32>>,
      Enum.reverse(child_ids),
      Enum.reverse(child_binaries)
    ]

    {record, child_total_count + 1}
  end

  defp encode_node_record_with_taps(
         %Dala.Node{id: id, type: type, props: props, children: children},
         nif,
         platform,
         ctx
       ) do
    node_id = hash_id(id)
    layout_hash = compute_layout_hash_of(type, props, children)
    {encoded_props, own_taps} = encode_props_with_taps(props, nif, platform, ctx)

    {child_binaries, child_ids, all_taps, child_total_count} =
      Enum.reduce(children, {[], [], own_taps, 0}, fn child, {bins, ids, taps, count} ->
        {bin, sub_count, child_taps} =
          encode_node_record_with_taps(child, nif, platform, ctx)

        {[bin | bins], [<<hash_id(child.id)::little-64>> | ids], taps ++ child_taps,
         count + sub_count}
      end)

    record = [
      <<node_id::little-64, kind_to_byte(type)::8, layout_hash::little-64>>,
      encoded_props,
      <<length(children)::little-32>>,
      Enum.reverse(child_ids),
      Enum.reverse(child_binaries)
    ]

    {record, child_total_count + 1, all_taps}
  end

  defp compute_layout_hash_of(type, props, children) do
    Dala.Protocol.Hash.layout_hash(type, props, children)
  end

  defp encode_props(props) when is_map(props) do
    entries =
      props
      |> Map.to_list()
      |> Enum.sort_by(fn {key, _value} -> to_string(key) end)
      |> Enum.map(fn {key, value} -> encode_single_prop(key, value) end)
      |> Enum.reject(&is_nil/1)

    fields = Enum.map(entries, fn {tag, payload} -> encode_tlv(tag, payload) end)

    [<<length(entries)::little-16>>, fields]
  end

  defp encode_props_with_taps(props, nif, _platform, _ctx) when is_map(props) do
    {entries, taps} =
      props
      |> Map.to_list()
      |> Enum.sort_by(fn {key, _value} -> to_string(key) end)
      |> Enum.reduce({[], []}, fn {key, value}, {entries, taps} ->
        case event_handle(key, value, nif) do
          {:ok, handle} when is_integer(handle) ->
            canonical = Map.get(@event_key_aliases, key, key)
            tag = Protocol.property_to_tag(canonical)
            entry = {tag, <<handle::little-64>>}
            {[entry | entries], [handle | taps]}

          :none ->
            case encode_single_prop(key, value) do
              nil -> {entries, taps}
              entry -> {[entry | entries], taps}
            end
        end
      end)

    fields =
      entries
      |> Enum.reverse()
      |> Enum.map(fn {tag, payload} -> encode_tlv(tag, payload) end)

    {[<<length(entries)::little-16>>, fields], Enum.reverse(taps)}
  end

  defp event_handle(key, value, nif) do
    canonical = Map.get(@event_key_aliases, key, key)

    if canonical in @event_keys do
      case value do
        {pid, tag} when is_pid(pid) -> {:ok, nif.register_tap({pid, tag})}
        pid when is_pid(pid) -> {:ok, nif.register_tap(pid)}
        _ -> :none
      end
    else
      :none
    end
  end

  defp encode_single_prop(key, value) do
    key = Map.get(@prop_key_aliases, key, key)

    case Protocol.property_to_tag(key) do
      nil ->
        nil

      tag ->
        case Protocol.property_type(tag) do
          nil -> nil
          type -> encode_typed_prop(tag, type, value)
        end
    end
  end

  @color_tags [3, 4, 130, 131]

  defp encode_typed_prop(tag, "string", value) when tag in @color_tags do
    case resolve_color(value) do
      nil -> nil
      hex -> {tag, hex}
    end
  end

  defp encode_typed_prop(_tag, "string", value) when is_atom(value) and not is_nil(value),
    do: nil

  defp encode_typed_prop(tag, "string", value) when is_binary(value), do: {tag, value}

  defp encode_typed_prop(tag, "f32", value) when is_number(value),
    do: {tag, encode_f32(value)}

  defp encode_typed_prop(tag, "f32", value) when is_atom(value) do
    case resolve_number_token(value) do
      nil -> nil
      number -> {tag, encode_f32(number)}
    end
  end

  defp encode_typed_prop(tag, "i32", value) when is_integer(value),
    do: {tag, <<value::little-signed-32>>}

  defp encode_typed_prop(tag, "u64", value) when is_integer(value) and value >= 0,
    do: {tag, <<value::little-64>>}

  defp encode_typed_prop(tag, "bool", value) when is_boolean(value),
    do: {tag, <<bool_byte(value)::8>>}

  defp encode_typed_prop(tag, "u16", value)
       when is_integer(value) and value >= 0 and value <= 0xFFFF, do: {tag, <<value::little-16>>}

  defp encode_typed_prop(tag, "enum8", value) when is_atom(value) do
    case Map.get(Protocol.enum_values(tag), value) do
      nil -> nil
      byte -> {tag, <<byte::8>>}
    end
  end

  defp encode_typed_prop(tag, "json", value) when is_list(value) do
    case Jason.encode(value) do
      {:ok, json} -> {tag, json}
      _ -> nil
    end
  end

  defp encode_typed_prop(_tag, _type, _value), do: nil

  defp encode_tlv(tag, payload) do
    <<tag::8, byte_size(payload)::little-16, payload::binary>>
  end

  defp encode_patch({:insert, parent_id, index, %Dala.Node{} = node}) do
    {record, _count} = encode_node_record(node)

    [
      <<Protocol.opcode(:create_node)::8, hash_id(parent_id)::little-64, index::little-32>>,
      record
    ]
  end

  defp encode_patch({:remove, id}) do
    [<<Protocol.opcode(:remove)::8, hash_id(id)::little-64>>]
  end

  defp encode_patch({:update_props, id, props}) do
    [
      <<Protocol.opcode(:update)::8, hash_id(id)::little-64>>,
      encode_props(props)
    ]
  end

  defp encode_patch({:replace, id, %Dala.Node{} = node}) do
    {record, _count} = encode_node_record(node)

    [
      <<Protocol.opcode(:replace_node)::8, hash_id(id)::little-64>>,
      record
    ]
  end

  defp encode_patch({:patch_node, id, field_mask, changed_props}) do
    encode_patch_node(id, field_mask, changed_props)
  end

  defp encode_patch({:set_text, id, text}), do: encode_set_text(id, text)
  defp encode_patch({:set_style, id, props}), do: encode_set_style(id, props)

  defp encode_patch({:register_string, string_id, text}),
    do: encode_register_string(string_id, text)

  defp encode_patch({:event, target_id, event_type, timestamp, payload}),
    do: encode_event(target_id, event_type, timestamp, payload)

  defp resolve_color(value) when is_binary(value) do
    case value do
      "#" <> rest when byte_size(rest) == 6 ->
        "#" <> String.upcase(rest)

      "#" <> rest when byte_size(rest) == 8 ->
        # ARGB hex — protocol color strings are #RRGGBB.
        "#" <> String.upcase(String.slice(rest, 2, 6))

      _ ->
        # Preserve unknown named/legacy color strings for backward compatibility.
        value
    end
  end

  defp resolve_color(value) when is_integer(value) do
    "#" <>
      String.upcase(
        Integer.to_string(Bitwise.band(value, 0xFFFFFF), 16)
        |> String.pad_leading(6, "0")
      )
  end

  defp resolve_color(value) when is_atom(value) and not is_nil(value) do
    resolved =
      try do
        Dala.Theme.resolve(value)
      rescue
        _ -> nil
      catch
        _, _ -> nil
      end

    cond do
      is_binary(resolved) ->
        resolve_color(resolved)

      is_integer(resolved) ->
        resolve_color(resolved)

      true ->
        case Map.get(Tokens.colors(), value) do
          nil -> nil
          int -> resolve_color(int)
        end
    end
  end

  defp resolve_color(_), do: nil

  defp resolve_number_token(token) when is_atom(token) do
    resolved =
      try do
        Dala.Theme.resolve(token)
      rescue
        _ -> nil
      catch
        _, _ -> nil
      end

    case resolved do
      number when is_number(number) ->
        number * 1.0

      _ ->
        case Map.get(Tokens.text_sizes(), token) do
          nil -> nil
          number -> number * 1.0
        end
    end
  end

  defp encode_f32(value) when is_integer(value), do: <<value * 1.0::float-little-32>>
  defp encode_f32(value), do: <<value::float-little-32>>

  defp bool_byte(true), do: 1
  defp bool_byte(false), do: 0

  defp kind_to_byte(:lazy_list), do: kind_to_byte(:list)

  defp kind_to_byte(kind) do
    Map.get(Protocol.kind_to_byte_map(), kind) ||
      raise "Unknown component: #{inspect(kind)}"
  end
end

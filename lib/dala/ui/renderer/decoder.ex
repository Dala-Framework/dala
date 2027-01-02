defmodule Dala.Ui.Renderer.Decoder do
  @moduledoc false

  import Bitwise

  alias Dala.Ui.Renderer.Protocol

  @limits Protocol.limits()

  @type protocol_error :: {:protocol_error, term()}

  @type tree_state :: %{
          root_id: non_neg_integer() | nil,
          nodes: %{non_neg_integer() => map()},
          generation: non_neg_integer()
        }

  @spec decode_tree(binary()) :: {:ok, tree_state()} | {:error, protocol_error()}
  def decode_tree(binary) when is_binary(binary) do
    with {:ok, header, rest} <- parse_header(binary, :full_tree) do
      if header.count == 0 do
        with :ok <- check(rest == <<>>, {:trailing_bytes, byte_size(rest)}) do
          {:ok, %{root_id: nil, nodes: %{}, generation: header.generation}}
        end
      else
        with {:ok, root_node, nodes, rest} <- decode_node_record(rest, 0, nil, %{}),
             :ok <-
               check(
                 header.count == map_size(nodes),
                 {:node_count_mismatch, header.count, map_size(nodes)}
               ),
             :ok <- check(rest == <<>>, {:trailing_bytes, byte_size(rest)}) do
          {:ok, %{root_id: root_node.id, nodes: nodes, generation: header.generation}}
        end
      end
    end
  end

  def decode_tree(_other), do: error(:invalid_input)

  @spec decode_frame(binary()) :: {:ok, [map()]} | {:error, protocol_error()}
  def decode_frame(binary) when is_binary(binary) do
    with {:ok, header, rest} <- parse_header(binary, :patch_frame),
         {:ok, ops, rest, _strings} <- decode_ops(rest, header.count, [], %{}),
         :ok <- check(rest == <<>>, {:trailing_bytes, byte_size(rest)}) do
      {:ok, ops}
    end
  end

  def decode_frame(_other), do: error(:invalid_input)

  @spec decode_frame_with_generation(binary()) ::
          {:ok, [map()], non_neg_integer()} | {:error, protocol_error()}
  def decode_frame_with_generation(binary) when is_binary(binary) do
    with {:ok, header, rest} <- parse_header(binary, :patch_frame),
         {:ok, ops, rest, _strings} <- decode_ops(rest, header.count, [], %{}),
         :ok <- check(rest == <<>>, {:trailing_bytes, byte_size(rest)}) do
      {:ok, ops, header.generation}
    end
  end

  def decode_frame_with_generation(_other), do: error(:invalid_input)

  defp parse_header(binary, expected_type) do
    with {:ok, m0, rest} <- read_u8(binary),
         :ok <- check(m0 == Protocol.magic_byte_0(), :invalid_magic),
         {:ok, m1, rest} <- read_u8(rest),
         :ok <- check(m1 == Protocol.magic_byte_1(), :invalid_magic),
         {:ok, version, rest} <- read_u16(rest),
         :ok <- check_version(version),
         {:ok, flags, rest} <- read_u16(rest),
         :ok <- check(flags == 0, {:unsupported_flags, flags}),
         {:ok, msg_type, rest} <- read_u8(rest),
         {:ok, _reserved, rest} <- read_u8(rest),
         {:ok, generation, rest} <- read_u64(rest),
         {:ok, count, rest} <- read_u32(rest),
         :ok <- check_msg_type(msg_type, expected_type),
         :ok <- check_count(count, expected_type) do
      {:ok,
       %{
         version: version,
         flags: flags,
         msg_type: msg_type,
         generation: generation,
         count: count
       }, rest}
    end
  end

  defp check_version(version) do
    if version == Protocol.version(), do: :ok, else: error({:unsupported_version, version})
  end

  defp check_msg_type(got, expected) do
    expected_byte = Protocol.msg_type(expected)

    cond do
      got == expected_byte -> :ok
      got in Map.values(Protocol.msg_types()) -> error({:unexpected_msg_type, got})
      true -> error({:unknown_msg_type, got})
    end
  end

  defp check_count(count, :full_tree) do
    check(count <= @limits.max_node_count, {:limit_exceeded, :node_count})
  end

  defp check_count(count, :patch_frame) do
    check(count <= @limits.max_op_count, {:limit_exceeded, :op_count})
  end

  defp decode_kind(byte) do
    case Protocol.byte_to_kind(byte) do
      nil -> error({:unknown_node_kind, byte})
      kind -> {:ok, kind}
    end
  end

  defp decode_node_record(binary, depth, parent_id, strings) do
    with :ok <- check_depth(depth),
         {:ok, id, rest} <- read_u64(binary),
         {:ok, kind_byte, rest} <- read_u8(rest),
         {:ok, kind} <- decode_kind(kind_byte),
         {:ok, layout_hash, rest} <- read_u64(rest),
         {:ok, props, _tags, rest} <- decode_props_section(rest, strings),
         {:ok, events, rest} <- decode_event_bindings_section(rest),
         {:ok, child_count, rest} <- read_u32(rest),
         :ok <-
           check(child_count <= @limits.max_children_per_node, {:limit_exceeded, :child_count}),
         {:ok, child_ids, rest} <- read_u64_list(rest, child_count, []),
         {:ok, actual_child_ids, child_nodes, rest} <-
           decode_children(rest, child_count, depth + 1, id, strings),
         :ok <-
           check(child_ids == actual_child_ids, {:child_id_mismatch, child_ids, actual_child_ids}) do
      node = %{
        id: id,
        kind: kind,
        layout_hash: layout_hash,
        props: props,
        events: events,
        children: child_ids,
        parent: parent_id
      }

      with {:ok, nodes} <- insert_node(child_nodes, id, node) do
        {:ok, node, nodes, rest}
      end
    end
  end

  defp decode_children(binary, 0, _depth, _parent_id, _strings) do
    {:ok, [], %{}, binary}
  end

  defp decode_children(binary, count, depth, parent_id, strings) when count > 0 do
    with {:ok, node, subtree, rest} <- decode_node_record(binary, depth, parent_id, strings),
         {:ok, more_ids, more_nodes, rest} <-
           decode_children(rest, count - 1, depth, parent_id, strings),
         {:ok, nodes} <- merge_nodes(subtree, more_nodes) do
      {:ok, [node.id | more_ids], nodes, rest}
    end
  end

  defp decode_event_bindings_section(binary) do
    with {:ok, count, rest} <- read_u16(binary),
         :ok <- check(count <= @limits.max_events_per_node, {:limit_exceeded, :event_count}) do
      decode_event_bindings(rest, count, [])
    end
  end

  defp decode_event_bindings(binary, 0, acc), do: {:ok, Enum.reverse(acc), binary}

  defp decode_event_bindings(binary, remaining, acc) when remaining > 0 do
    with {:ok, kind_byte, rest} <- read_u8(binary),
         {:ok, kind} <- decode_event_kind(kind_byte),
         {:ok, reg_id, rest} <- read_u64(rest) do
      if Enum.any?(acc, fn {existing, _} -> existing == kind end) do
        error({:duplicate_event_binding, kind})
      else
        decode_event_bindings(rest, remaining - 1, [{kind, reg_id} | acc])
      end
    end
  end

  defp decode_event_kind(byte) do
    case Protocol.byte_to_event_kind(byte) do
      nil -> error({:unknown_event_kind, byte})
      kind -> {:ok, kind}
    end
  end

  defp decode_props_section(binary, strings) do
    with {:ok, count, rest} <- read_u16(binary),
         :ok <- check(count <= @limits.max_props_per_node, {:limit_exceeded, :prop_count}),
         {:ok, props, tags, rest} <- decode_props(rest, count, %{}, [], strings) do
      {:ok, props, Enum.reverse(tags), rest}
    end
  end

  defp decode_props(binary, 0, acc, tags, _strings) do
    {:ok, acc, tags, binary}
  end

  defp decode_props(binary, remaining, acc, tags, strings) when remaining > 0 do
    with {:ok, tag, rest} <- read_u8(binary),
         {:ok, len, rest} <- read_u16(rest),
         {:ok, payload, rest} <- read_bytes(rest, len),
         {:ok, decoded} <- decode_prop_value(tag, payload, strings) do
      case decoded do
        :skip ->
          decode_props(rest, remaining - 1, acc, tags, strings)

        {prop, value, canonical_tag} ->
          if Map.has_key?(acc, prop) do
            error({:duplicate_prop, prop})
          else
            decode_props(
              rest,
              remaining - 1,
              Map.put(acc, prop, value),
              [canonical_tag | tags],
              strings
            )
          end
      end
    end
  end

  defp decode_prop_value(tag, payload, strings) when tag in 128..131 do
    if byte_size(payload) != 2 do
      error({:invalid_prop_width, tag, byte_size(payload)})
    else
      <<string_id::little-16>> = payload

      case Map.fetch(strings, string_id) do
        {:ok, string} ->
          base_prop = %{128 => :text, 129 => :title, 130 => :color, 131 => :background}[tag]
          {:ok, {base_prop, string, Protocol.property_to_tag(base_prop)}}

        :error ->
          error({:unknown_interned_string, string_id})
      end
    end
  end

  defp decode_prop_value(tag, payload, _strings) do
    prop = Protocol.tag_to_property(tag)
    type = Protocol.property_type(tag)

    case type do
      nil ->
        {:ok, :skip}

      "string" ->
        with :ok <- validate_utf8(payload, tag) do
          {:ok, {prop, payload, tag}}
        end

      "f32" ->
        with {:ok, <<value::float-little-32>>} <- exact_payload(payload, 4, tag) do
          {:ok, {prop, value, tag}}
        end

      "i32" ->
        with {:ok, <<value::little-signed-32>>} <- exact_payload(payload, 4, tag) do
          {:ok, {prop, value, tag}}
        end

      "u64" ->
        with {:ok, <<value::little-64>>} <- exact_payload(payload, 8, tag) do
          {:ok, {prop, value, tag}}
        end

      "u16" ->
        with {:ok, <<value::little-16>>} <- exact_payload(payload, 2, tag) do
          {:ok, {prop, value, tag}}
        end

      "bool" ->
        case payload do
          <<0>> -> {:ok, {prop, false, tag}}
          <<1>> -> {:ok, {prop, true, tag}}
          other -> error({:invalid_bool, tag, byte_size(other)})
        end

      "enum8" ->
        with {:ok, <<byte>>} <- exact_payload(payload, 1, tag) do
          inverse = Map.new(Protocol.enum_values(tag), fn {name, value} -> {value, name} end)

          case Map.fetch(inverse, byte) do
            {:ok, name} -> {:ok, {prop, name, tag}}
            :error -> error({:invalid_enum_value, tag, byte})
          end
        end

      "json" ->
        with :ok <- validate_utf8(payload, tag),
             {:ok, value} <- Jason.decode(payload) do
          {:ok, {prop, value, tag}}
        else
          {:error, %Jason.DecodeError{}} -> error({:invalid_json, tag})
          {:error, _} = err -> err
        end

      "scalar" ->
        decode_scalar_value(tag, prop, payload)
    end
  end

  defp decode_scalar_value(tag, _prop, <<>>) do
    error({:invalid_scalar_marker, tag, nil})
  end

  defp decode_scalar_value(tag, prop, <<marker, rest::binary>>) do
    case Protocol.scalar_type(marker) do
      :string ->
        with :ok <- validate_utf8(rest, tag) do
          {:ok, {prop, rest, tag}}
        end

      :bool ->
        decode_scalar_bool(tag, prop, marker, rest)

      :int64 ->
        with {:ok, payload} <- exact_scalar_payload(tag, marker, rest, 8) do
          <<value::little-signed-64>> = payload
          {:ok, {prop, value, tag}}
        end

      :float64 ->
        with {:ok, payload} <- exact_scalar_payload(tag, marker, rest, 8) do
          decode_scalar_float(tag, prop, payload)
        end

      nil ->
        error({:invalid_scalar_marker, tag, marker})
    end
  end

  defp decode_scalar_bool(tag, prop, _marker, <<byte>>) when byte in [0, 1] do
    {:ok, {prop, byte == 1, tag}}
  end

  defp decode_scalar_bool(tag, _prop, _marker, <<byte>>) do
    error({:invalid_scalar_bool, tag, byte})
  end

  defp decode_scalar_bool(tag, _prop, marker, rest) do
    error({:invalid_scalar_width, tag, marker, byte_size(rest)})
  end

  defp decode_scalar_float(tag, prop, payload) do
    <<bits::little-unsigned-64>> = payload
    <<_sign::1, exponent::11, _mantissa::52>> = <<bits::unsigned-64>>

    if exponent == 0x7FF do
      error({:non_finite_float, tag})
    else
      <<value::float-little-64>> = payload
      {:ok, {prop, value, tag}}
    end
  end

  defp exact_scalar_payload(tag, marker, payload, expected_size) do
    if byte_size(payload) == expected_size do
      {:ok, payload}
    else
      error({:invalid_scalar_width, tag, marker, byte_size(payload)})
    end
  end

  defp decode_ops(binary, 0, acc, strings), do: {:ok, Enum.reverse(acc), binary, strings}

  defp decode_ops(binary, remaining, acc, strings) when remaining > 0 do
    with {:ok, opcode, rest} <- read_u8(binary),
         {:ok, op, strings, rest} <- decode_opcode(opcode, rest, strings) do
      decode_ops(rest, remaining - 1, [op | acc], strings)
    end
  end

  defp decode_opcode(opcode, binary, strings) do
    op_name = opcode_name(opcode)

    if is_nil(op_name) do
      error({:unknown_opcode, opcode})
    else
      decode_op(op_name, binary, strings)
    end
  end

  defp decode_op(:create_node, binary, strings) do
    with {:ok, parent, rest} <- read_u64(binary),
         {:ok, index, rest} <- read_u32(rest),
         {:ok, node, nodes, rest} <- decode_node_record(rest, 0, parent, strings) do
      {:ok, %{op: :create_node, parent: parent, index: index, node: node, nodes: nodes}, strings,
       rest}
    end
  end

  defp decode_op(:remove, binary, strings) do
    with {:ok, id, rest} <- read_u64(binary) do
      {:ok, %{op: :remove, id: id}, strings, rest}
    end
  end

  defp decode_op(:update, binary, strings) do
    with {:ok, id, rest} <- read_u64(binary),
         {:ok, props, _tags, rest} <- decode_props_section(rest, strings) do
      {:ok, %{op: :update, id: id, props: props}, strings, rest}
    end
  end

  defp decode_op(:patch_node, binary, strings) do
    with {:ok, id, rest} <- read_u64(binary),
         {:ok, mask, rest} <- read_u64(rest),
         {:ok, props, tags, rest} <- decode_props_section(rest, strings),
         {:ok, expected_mask} <- mask_for_tags(tags),
         :ok <- check(mask == expected_mask, {:field_mask_mismatch, mask, expected_mask}) do
      {:ok, %{op: :patch_node, id: id, mask: mask, props: props}, strings, rest}
    end
  end

  defp decode_op(:register_string, binary, strings) do
    with {:ok, id, rest} <- read_u16(binary),
         {:ok, len, rest} <- read_u16(rest),
         {:ok, bytes, rest} <- read_bytes(rest, len),
         :ok <- validate_utf8(bytes, :register_string) do
      {:ok, %{op: :register_string, id: id, text: bytes}, Map.put(strings, id, bytes), rest}
    end
  end

  defp decode_op(:set_text, binary, strings) do
    with {:ok, id, rest} <- read_u64(binary),
         {:ok, len, rest} <- read_u16(rest),
         {:ok, bytes, rest} <- read_bytes(rest, len),
         :ok <- validate_utf8(bytes, :set_text) do
      {:ok, %{op: :set_text, id: id, text: bytes}, strings, rest}
    end
  end

  defp decode_op(:set_style, binary, strings) do
    with {:ok, id, rest} <- read_u64(binary),
         {:ok, props, _tags, rest} <- decode_props_section(rest, strings) do
      {:ok, %{op: :set_style, id: id, props: props}, strings, rest}
    end
  end

  defp decode_op(:event, binary, strings) do
    with {:ok, target_id, rest} <- read_u64(binary),
         {:ok, event_type, rest} <- read_u8(rest),
         {:ok, timestamp, rest} <- read_u64(rest),
         {:ok, payload_len, rest} <- read_u16(rest),
         {:ok, payload, rest} <- read_bytes(rest, payload_len),
         :ok <-
           check(payload_len <= @limits.max_events_payload, {:limit_exceeded, :event_payload}) do
      {:ok,
       %{
         op: :event,
         target_id: target_id,
         event_type: event_type,
         timestamp: timestamp,
         payload: payload
       }, strings, rest}
    end
  end

  defp decode_op(:update_events, binary, strings) do
    with {:ok, id, rest} <- read_u64(binary),
         {:ok, events, rest} <- decode_event_bindings_section(rest) do
      {:ok, %{op: :update_events, id: id, events: events}, strings, rest}
    end
  end

  defp decode_op(:replace_node, binary, strings) do
    with {:ok, id, rest} <- read_u64(binary),
         {:ok, node, nodes, rest} <- decode_node_record(rest, 0, nil, strings) do
      {:ok, %{op: :replace_node, id: id, node: node, nodes: nodes}, strings, rest}
    end
  end

  defp opcode_name(opcode) do
    Enum.find_value(Protocol.opcodes(), fn {name, byte} ->
      if byte == opcode, do: name
    end)
  end

  defp mask_for_tags(tags) do
    Enum.reduce_while(tags, {:ok, 0}, fn tag, {:ok, mask} ->
      if tag >= 1 and tag <= 64 do
        {:cont, {:ok, mask ||| 1 <<< (tag - 1)}}
      else
        {:halt, error({:unmaskable_property_tag, tag})}
      end
    end)
  end

  defp exact_payload(payload, expected_size, tag) do
    if byte_size(payload) == expected_size do
      {:ok, payload}
    else
      error({:invalid_prop_width, tag, byte_size(payload)})
    end
  end

  defp validate_utf8(payload, context) do
    if String.valid?(payload), do: :ok, else: error({:invalid_utf8, context})
  end

  defp check_depth(depth) do
    check(depth <= @limits.max_tree_depth, {:limit_exceeded, :tree_depth})
  end

  defp insert_node(nodes, id, node) do
    if Map.has_key?(nodes, id) do
      error({:duplicate_node_id, id})
    else
      {:ok, Map.put(nodes, id, node)}
    end
  end

  defp merge_nodes(left, right) do
    Enum.reduce_while(right, {:ok, left}, fn {id, node}, {:ok, acc} ->
      if Map.has_key?(acc, id) do
        {:halt, error({:duplicate_node_id, id})}
      else
        {:cont, {:ok, Map.put(acc, id, node)}}
      end
    end)
  end

  defp read_u64_list(binary, 0, acc), do: {:ok, Enum.reverse(acc), binary}

  defp read_u64_list(binary, count, acc) when count > 0 do
    with {:ok, id, rest} <- read_u64(binary) do
      read_u64_list(rest, count - 1, [id | acc])
    end
  end

  defp read_u8(<<value::8, rest::binary>>), do: {:ok, value, rest}
  defp read_u8(_), do: error(:truncated_u8)

  defp read_u16(<<value::little-16, rest::binary>>), do: {:ok, value, rest}
  defp read_u16(_), do: error(:truncated_u16)

  defp read_u32(<<value::little-32, rest::binary>>), do: {:ok, value, rest}
  defp read_u32(_), do: error(:truncated_u32)

  defp read_u64(<<value::little-64, rest::binary>>), do: {:ok, value, rest}
  defp read_u64(_), do: error(:truncated_u64)

  defp read_bytes(binary, length) when is_integer(length) and length >= 0 do
    if byte_size(binary) >= length do
      bytes = binary_part(binary, 0, length)
      rest = binary_part(binary, length, byte_size(binary) - length)
      {:ok, bytes, rest}
    else
      error({:truncated_bytes, length})
    end
  end

  defp check(condition, reason) do
    if condition, do: :ok, else: error(reason)
  end

  defp error(reason), do: {:error, {:protocol_error, reason}}
end

defmodule Dala.Ui.Renderer.Encoder do
  @moduledoc false

  @protocol_version 3
  @magic_byte_0 0xDA
  @magic_byte_1 0xA1

  @op_frame_begin 0x00
  @op_create_node 0x01
  @op_remove 0x02
  @op_update 0x03
  @op_patch_node 0x04
  @op_register_string 0x05
  @op_set_text 0x06
  @op_set_style 0x07
  @op_event 0x08
  @op_frame_end 0xFF

  # Stable kind order. Original components are in the pre-0.8 alphabetical order
  # to preserve binary protocol indices; new components are appended.
  # Stable kind order. Original components are in the pre-0.8 alphabetical order
  # to preserve binary protocol indices; new components are appended.
  @component_kind_order [
    :activity_indicator,
    :app_bar,
    :avatar,
    :badge,
    :bottom_sheet,
    :box,
    :button,
    :camera_preview,
    :card,
    :carousel,
    :checkbox,
    :chip,
    :column,
    :date_picker,
    :divider,
    :empty_state,
    :fab,
    :grid,
    :icon,
    :icon_button,
    :image,
    :list,
    :list_item,
    :menu,
    :modal,
    :native_view,
    :nav_bar,
    :nav_drawer,
    :nav_rail,
    :pressable,
    :progress_bar,
    :radio,
    :refresh_control,
    :row,
    :safe_area,
    :scroll,
    :search_bar,
    :segmented_button,
    :skeleton,
    :slider,
    :snackbar,
    :spacer,
    :status_bar,
    :stepper,
    :switch,
    :tab_bar,
    :text,
    :text_field,
    :time_picker,
    :toggle,
    :tooltip,
    :video,
    :webview,
    :dropdown_select,
    :link,
    :pager,
    :rich_text,
    :swipe_actions
  ]

  @component_kinds (
                     known = @component_kind_order
                     known_set = MapSet.new(known)

                     extras =
                       Dala.Ui.Component.all()
                       |> Enum.map(fn {name, _} -> name end)
                       |> Enum.reject(&MapSet.member?(known_set, &1))
                       |> Enum.sort()

                     (known ++ extras) |> Enum.with_index() |> Map.new()
                   )

  @spec encode_tree(Dala.Node.t()) :: binary()
  def encode_tree(%Dala.Node{} = node) do
    {binary, node_count} = encode_tree_node(node)

    IO.iodata_to_binary([
      <<@magic_byte_0::8, @magic_byte_1::8, @protocol_version::little-16, 0::little-16,
        node_count::little-64>>,
      binary
    ])
  end

  defp encode_tree_node(%Dala.Node{id: id, type: type, props: props, children: children}) do
    node_id = hash_id(id)
    child_count = length(children)

    {child_binaries, child_ids, total_count} =
      encode_children_binary(children, child_count, {[], [], 0})

    node_binary = [
      <<node_id::little-64>>,
      <<kind_to_byte(type)::8>>,
      encode_props(props),
      <<child_count::little-32>>,
      child_ids
    ]

    {[node_binary | child_binaries], total_count + 1}
  end

  defp encode_children_binary([], 0, {bins, ids, count}), do: {bins, ids, count}

  defp encode_children_binary(children, _count, acc) do
    {bins, ids, count} =
      Enum.reduce(children, acc, fn child, {bins, ids, cnt} ->
        {bin, child_count} = encode_tree_node(child)
        {[bin | bins], [<<hash_id(child.id)::little-64>> | ids], cnt + child_count}
      end)

    {Enum.reverse(bins), Enum.reverse(ids), count}
  end

  @spec encode_tree_with_taps(Dala.Node.t(), module(), atom(), map()) :: {binary(), list()}
  def encode_tree_with_taps(%Dala.Node{} = node, nif, platform, ctx) do
    {binary, taps, node_count} = encode_tree_node_with_taps(node, nif, platform, ctx, 0)

    {IO.iodata_to_binary([
       <<@magic_byte_0::8, @magic_byte_1::8, @protocol_version::little-16, 0::little-16,
         node_count::little-64>>,
       binary
     ]), taps}
  end

  defp encode_tree_node_with_taps(
         %Dala.Node{id: id, type: type, props: props, children: children},
         nif,
         platform,
         ctx,
         _tap_acc
       ) do
    node_id = hash_id(id)
    {encoded_props, tap_handles} = encode_props_with_taps(props, nif, platform, ctx)

    {child_binaries, child_ids, all_taps, _child_count} =
      Enum.reduce(children, {[], [], tap_handles, 0}, fn child, {bins, ids, taps, cnt} ->
        {bin, child_taps, sub_count} = encode_tree_node_with_taps(child, nif, platform, ctx, taps)
        {[bin | bins], [<<hash_id(child.id)::little-64>> | ids], child_taps, cnt + sub_count}
      end)

    child_count = length(children)

    node_binary = [
      <<node_id::little-64>>,
      <<kind_to_byte(type)::8>>,
      encoded_props,
      <<child_count::little-32>>,
      Enum.reverse(child_ids)
    ]

    {[node_binary | Enum.reverse(child_binaries)], all_taps, child_count + 1}
  end

  @spec encode_frame([Dala.Diff.patch()]) :: binary()
  def encode_frame(patches) when is_list(patches) do
    body = Enum.flat_map(patches, &encode_patch/1)

    IO.iodata_to_binary([
      <<@magic_byte_0::8, @magic_byte_1::8, @protocol_version::little-16,
        length(patches)::little-16>>,
      <<@op_frame_begin::8>>,
      body,
      <<@op_frame_end::8>>
    ])
  end

  defp encode_patch({:insert, parent_id, index, %Dala.Node{} = node}) do
    id = hash_id(node.id)
    parent = hash_id(parent_id)
    layout_hash = compute_layout_hash(node)

    [
      <<@op_create_node::8, id::little-64, parent::little-64, index::little-32,
        kind_to_byte(node.type)::8, layout_hash::little-64>>,
      encode_props(node.props),
      encode_children(node.children)
    ]
  end

  defp encode_patch({:remove, id}) do
    [<<@op_remove::8, hash_id(id)::little-64>>]
  end

  defp encode_patch({:update_props, id, props}) do
    [<<@op_update::8, hash_id(id)::little-64>>, encode_props(props)]
  end

  defp encode_patch({:replace, id, %Dala.Node{} = node}) do
    old_id = hash_id(id)
    new_id = hash_id(node.id)
    layout_hash = compute_layout_hash(node)

    [
      <<@op_remove::8, old_id::little-64>>,
      <<@op_create_node::8, new_id::little-64, 0::little-64, 0::little-32,
        kind_to_byte(node.type)::8, layout_hash::little-64>>,
      encode_props(node.props),
      encode_children(node.children)
    ]
  end

  defp encode_patch({:patch_node, id, field_mask, changed_props}) do
    [
      <<@op_patch_node::8, hash_id(id)::little-64, field_mask::little-16>>,
      encode_masked_props(changed_props)
    ]
  end

  @spec encode_patch_node(String.t() | atom(), non_neg_integer(), map()) :: binary()
  def encode_patch_node(id, field_mask, changed_props) do
    IO.iodata_to_binary([
      <<@op_patch_node::8, hash_id(id)::little-64, field_mask::little-16>>,
      encode_masked_props(changed_props)
    ])
  end

  @spec encode_set_text(String.t() | atom(), binary()) :: binary()
  def encode_set_text(id, text) when is_binary(text) do
    IO.iodata_to_binary([
      <<@op_set_text::8, hash_id(id)::little-64, byte_size(text)::little-16>>,
      text
    ])
  end

  @spec encode_register_string(non_neg_integer(), binary()) :: binary()
  def encode_register_string(string_id, text) when is_integer(string_id) and is_binary(text) do
    IO.iodata_to_binary([
      <<@op_register_string::8, string_id::little-16, byte_size(text)::little-16>>,
      text
    ])
  end

  @spec encode_set_style(String.t() | atom(), map()) :: binary()
  def encode_set_style(id, props) when is_map(props) do
    IO.iodata_to_binary([
      <<@op_set_style::8, hash_id(id)::little-64>>,
      encode_props(props)
    ])
  end

  @spec encode_event(String.t() | atom(), non_neg_integer(), non_neg_integer(), binary()) ::
          binary()
  def encode_event(target_id, event_type, timestamp, payload) when is_binary(payload) do
    IO.iodata_to_binary([
      <<@op_event::8, hash_id(target_id)::little-64, event_type::8, timestamp::little-64,
        byte_size(payload)::little-16>>,
      payload
    ])
  end

  @spec compute_layout_hash(Dala.Node.t()) :: non_neg_integer()
  def compute_layout_hash(%Dala.Node{} = node) do
    Dala.Node.compute_layout_hash(node)
  end

  @spec hash_id(String.t() | atom()) :: non_neg_integer()
  def hash_id(id) do
    Dala.Node.stable_id(id)
  end

  defp encode_props(props) when is_map(props) do
    {fields, count} = collect_prop_fields(Map.to_list(props), [], 0)
    [<<count::8>>, fields]
  end

  defp encode_props_with_taps(props, nif, _platform, _ctx) when is_map(props) do
    {fields, count, taps} =
      Enum.reduce(Map.to_list(props), {[], 0, []}, fn
        {key, {pid, tag}}, {acc, cnt, ts}
        when key in [:on_tap, :on_change, :on_action, :on_dismiss] and is_pid(pid) ->
          handle = nif.register_tap({pid, tag})
          {[acc, encode_handle_field(key, handle)], cnt + 1, [handle | ts]}

        {key, pid}, {acc, cnt, ts}
        when key in [:on_tap, :on_change, :on_action, :on_dismiss] and is_pid(pid) ->
          handle = nif.register_tap(pid)
          {[acc, encode_handle_field(key, handle)], cnt + 1, [handle | ts]}

        {key, value}, {acc, cnt, ts} ->
          {field, c} = encode_single_prop(key, value)

          if field do
            {[acc, field], cnt + c, ts}
          else
            {acc, cnt, ts}
          end
      end)

    {[<<count::8>>, fields], taps}
  end

  defp encode_handle_field(:on_tap, handle), do: <<5::8, handle::little-64>>
  defp encode_handle_field(:on_change, handle), do: <<15::8, handle::little-64>>
  defp encode_handle_field(:on_action, handle), do: <<16::8, handle::little-64>>
  defp encode_handle_field(:on_dismiss, handle), do: <<17::8, handle::little-64>>

  defp encode_single_prop(key, value) do
    case key do
      :text when is_binary(value) ->
        encode_string_field(1, value)

      :title when is_binary(value) ->
        encode_string_field(2, value)

      :color when is_binary(value) ->
        encode_string_field(3, value)

      :background when is_binary(value) ->
        encode_string_field(4, value)

      :width when is_number(value) ->
        encode_float_field(6, value)

      :height when is_number(value) ->
        encode_float_field(7, value)

      :padding when is_number(value) ->
        encode_float_field(8, value)

      :flex_grow when is_number(value) ->
        encode_float_field(9, value)

      :flex_direction when is_atom(value) ->
        {<<10::8, flex_dir_byte(value)::8>>, 1}

      :justify_content when is_atom(value) ->
        {<<11::8, justify_byte(value)::8>>, 1}

      :align_items when is_atom(value) ->
        {<<12::8, align_byte(value)::8>>, 1}

      :thickness when is_number(value) ->
        encode_float_field(13, value)

      :fixed_size when is_number(value) ->
        encode_float_field(14, value)

      :label when is_binary(value) ->
        encode_string_field(18, value)

      :url when is_binary(value) ->
        encode_string_field(19, value)

      :placeholder when is_binary(value) ->
        encode_string_field(20, value)

      :disabled when is_boolean(value) ->
        encode_bool_field(21, value)

      :underline when is_boolean(value) ->
        encode_bool_field(22, value)

      :show_indicator when is_boolean(value) ->
        encode_bool_field(23, value)

      :index when is_integer(value) ->
        encode_i32_field(24, value)

      :selected_page when is_integer(value) ->
        encode_i32_field(24, value)

      :value when is_binary(value) ->
        encode_string_field(25, value)

      :selected_value when is_binary(value) ->
        encode_string_field(25, value)

      :options when is_list(value) ->
        encode_json_field(26, value)

      :spans when is_list(value) ->
        encode_json_field(27, value)

      :leading_actions when is_list(value) ->
        encode_json_field(28, value)

      :trailing_actions when is_list(value) ->
        encode_json_field(29, value)

      _ ->
        {nil, 0}
    end
  end

  defp encode_string_field(tag, value),
    do: {<<tag::8, byte_size(value)::little-16, value::binary>>, 1}

  defp encode_float_field(tag, value), do: {<<tag::8, value / 1 * 1.0::float-little-32>>, 1}
  defp encode_bool_field(tag, value), do: {<<tag::8, if(value, do: 1, else: 0)::8>>, 1}
  defp encode_i32_field(tag, value), do: {<<tag::8, value::little-signed-32>>, 1}

  defp encode_json_field(tag, value) do
    case Jason.encode(value) do
      {:ok, json} -> encode_string_field(tag, json)
      _ -> {nil, 0}
    end
  end

  defp collect_prop_fields([], acc, count), do: {acc, count}

  defp collect_prop_fields([{key, value} | rest], acc, count) do
    case {key, value} do
      {:on_tap, v} when is_integer(v) ->
        collect_prop_fields(rest, [acc, <<5::8, v::little-64>>], count + 1)

      {:on_change, v} when is_integer(v) ->
        collect_prop_fields(rest, [acc, <<15::8, v::little-64>>], count + 1)

      {:on_action, v} when is_integer(v) ->
        collect_prop_fields(rest, [acc, <<16::8, v::little-64>>], count + 1)

      {:on_dismiss, v} when is_integer(v) ->
        collect_prop_fields(rest, [acc, <<17::8, v::little-64>>], count + 1)

      _ ->
        case encode_single_prop(key, value) do
          {nil, 0} -> collect_prop_fields(rest, acc, count)
          {field, c} -> collect_prop_fields(rest, [acc, field], count + c)
        end
    end
  end

  defp encode_masked_props(changed_props) when is_map(changed_props) do
    fields =
      []
      |> maybe_encode_field(:text, changed_props)
      |> maybe_encode_field(:title, changed_props)
      |> maybe_encode_field(:color, changed_props)
      |> maybe_encode_field(:background, changed_props)
      |> maybe_encode_field(:on_tap, changed_props)
      |> maybe_encode_field(:width, changed_props)
      |> maybe_encode_field(:height, changed_props)
      |> maybe_encode_field(:padding, changed_props)
      |> maybe_encode_field(:flex_grow, changed_props)
      |> maybe_encode_field(:flex_direction, changed_props)
      |> maybe_encode_field(:justify_content, changed_props)
      |> maybe_encode_field(:align_items, changed_props)
      |> maybe_encode_field(:thickness, changed_props)
      |> maybe_encode_field(:fixed_size, changed_props)
      |> maybe_encode_field(:on_change, changed_props)
      |> maybe_encode_field(:on_action, changed_props)
      |> maybe_encode_field(:on_dismiss, changed_props)
      |> maybe_encode_field(:label, changed_props)
      |> maybe_encode_field(:url, changed_props)
      |> maybe_encode_field(:placeholder, changed_props)
      |> maybe_encode_field(:disabled, changed_props)
      |> maybe_encode_field(:underline, changed_props)
      |> maybe_encode_field(:show_indicator, changed_props)
      |> maybe_encode_field(:index, changed_props)
      |> maybe_encode_field(:selected_page, changed_props)
      |> maybe_encode_field(:value, changed_props)
      |> maybe_encode_field(:selected_value, changed_props)
      |> maybe_encode_field(:options, changed_props)
      |> maybe_encode_field(:spans, changed_props)
      |> maybe_encode_field(:leading_actions, changed_props)
      |> maybe_encode_field(:trailing_actions, changed_props)

    IO.iodata_to_binary(fields)
  end

  defp maybe_encode_field(acc, tag, changed_props) do
    case Map.get(changed_props, tag) do
      nil ->
        acc

      value ->
        encoded =
          case {tag, value} do
            {:on_tap, v} when is_integer(v) ->
              <<5::8, v::little-64>>

            {:on_change, v} when is_integer(v) ->
              <<15::8, v::little-64>>

            {:on_action, v} when is_integer(v) ->
              <<16::8, v::little-64>>

            {:on_dismiss, v} when is_integer(v) ->
              <<17::8, v::little-64>>

            _ ->
              {field, _count} = encode_single_prop(tag, value)
              field
          end

        if encoded, do: acc ++ [encoded], else: acc
    end
  end

  defp encode_children(children) do
    count = length(children)
    ids = Enum.map(children, fn %Dala.Node{id: id} -> <<hash_id(id)::little-64>> end)
    [<<count::little-32>>, ids]
  end

  defp kind_to_byte(kind),
    do: Map.get(@component_kinds, kind) || raise("Unknown component: #{inspect(kind)}")

  defp flex_dir_byte(:row), do: 1
  defp flex_dir_byte(_), do: 0

  defp justify_byte(:center), do: 1
  defp justify_byte(:end), do: 2
  defp justify_byte(:space_between), do: 3
  defp justify_byte(_), do: 0

  defp align_byte(:center), do: 1
  defp align_byte(:end), do: 2
  defp align_byte(:stretch), do: 3
  defp align_byte(_), do: 0
end

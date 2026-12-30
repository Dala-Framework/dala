defmodule Dala.Spark.Transformers.Render.Markers do
  @moduledoc false

  # Runtime helpers for row id tagging and legacy marker resolution.
  # Called by generated render AST (via Dala.Spark.Transformers.Render delegates).

  @doc false
  @spec resolve_loop_refs(term(), term(), String.t()) :: term()
  def resolve_loop_refs(node, var, row_id) when is_map(node) do
    node
    |> Map.put(:id, row_id)
    |> Map.update(:props, %{}, &resolve_loop_props(&1, var))
    |> Map.update(:children, [], fn children ->
      children
      |> Enum.with_index()
      |> Enum.map(fn {child, idx} ->
        resolve_loop_refs(child, var, "#{row_id}:c#{idx}")
      end)
    end)
  end

  def resolve_loop_refs(other, _var, _row_id), do: other

  @doc """
  Assign stable unique ids to a row's output nodes and their descendants.

  The first top-level node keeps `row_id` (preserving the historical
  `for:item-<key>` identity); sibling and descendant nodes get indexed suffixes.
  """
  @spec tag_row(term(), String.t()) :: term()
  def tag_row(nodes, row_id) when is_list(nodes) do
    nodes
    |> Enum.with_index()
    |> Enum.map(fn {node, idx} ->
      node_id = if idx == 0, do: row_id, else: "#{row_id}:c#{idx}"
      tag_node(node, node_id)
    end)
  end

  def tag_row(node, row_id), do: tag_node(node, row_id)

  @doc false
  @spec tag_node(term(), String.t()) :: term()
  def tag_node(node, id) when is_map(node) and not is_struct(node) do
    node
    |> Map.put(:id, id)
    |> update_nested_list(:children, fn _child, idx -> "#{id}:c#{idx}" end)
    |> update_nested_list(:then_children, fn _child, idx -> "#{id}:t#{idx}" end)
    |> update_nested_list(:else_children, fn _child, idx -> "#{id}:e#{idx}" end)
  end

  def tag_node(node, _id), do: node

  defp update_nested_list(node, key, id_fun) do
    case Map.get(node, key) do
      children when is_list(children) ->
        tagged =
          children
          |> Enum.with_index()
          |> Enum.map(fn {child, idx} -> tag_node(child, id_fun.(child, idx)) end)

        Map.put(node, key, tagged)

      _ ->
        node
    end
  end

  @doc false
  @spec key_string(term()) :: String.t()
  def key_string(nil), do: "nil"

  def key_string(value) when is_binary(value) or is_atom(value) or is_number(value),
    do: to_string(value)

  def key_string(value), do: inspect(value)

  @doc false
  @spec substitute_markers(term(), map(), map()) :: term()
  def substitute_markers({:dala_ref, [root | rest]}, _item, assigns) when is_atom(root),
    do: Dala.Renderer.fetch_path(assigns, [root | rest])

  def substitute_markers({:dala_ref, ref}, _item, assigns), do: Map.get(assigns, ref)

  def substitute_markers({:loop_ref, _marker, fields}, item, _assigns)
      when is_list(fields),
      do: Dala.Renderer.fetch_path(item, fields)

  def substitute_markers({:loop_ref, _marker, field}, item, _assigns) when is_atom(field),
    do: Map.get(item, field)

  def substitute_markers({:loop_ref, _marker}, item, _assigns), do: item

  def substitute_markers({:op, op, args}, item, assigns) when is_list(args),
    do: {:op, op, Enum.map(args, &substitute_markers(&1, item, assigns))}

  def substitute_markers({:map_ir, pairs}, item, assigns) when is_list(pairs) do
    {:map_ir,
     Enum.map(pairs, fn {k, v} ->
       {substitute_markers(k, item, assigns), substitute_markers(v, item, assigns)}
     end)}
  end

  def substitute_markers({a, b}, item, assigns),
    do: {substitute_markers(a, item, assigns), substitute_markers(b, item, assigns)}

  def substitute_markers({:{}, meta, elems}, item, assigns),
    do: {:{}, meta, Enum.map(elems, &substitute_markers(&1, item, assigns))}

  # Generic AST expression node (ref-bearing expression).
  def substitute_markers({form, meta, args}, item, assigns)
      when is_list(meta) and is_list(args) do
    {substitute_markers(form, item, assigns), meta,
     Enum.map(args, &substitute_markers(&1, item, assigns))}
  end

  def substitute_markers(value, item, assigns) when is_list(value),
    do: Enum.map(value, &substitute_markers(&1, item, assigns))

  def substitute_markers(value, item, assigns) when is_map(value) and not is_struct(value) do
    Map.new(value, fn {k, v} ->
      {substitute_markers(k, item, assigns), substitute_markers(v, item, assigns)}
    end)
  end

  def substitute_markers(value, _item, _assigns), do: value

  defp resolve_loop_props(props, var) when is_map(props) do
    Map.new(props, fn {k, v} -> {k, resolve_loop_value(v, var)} end)
  end

  defp resolve_loop_value({:loop_ref, _marker_var, fields}, var) when is_list(fields),
    do: Dala.Renderer.fetch_path(var, fields)

  defp resolve_loop_value({:loop_ref, _marker_var, field}, var) when is_atom(field),
    do: Map.get(var, field)

  defp resolve_loop_value({:loop_ref, _marker_var}, var), do: var

  defp resolve_loop_value({a, b}, var),
    do: {resolve_loop_value(a, var), resolve_loop_value(b, var)}

  defp resolve_loop_value({:{}, meta, elems}, var),
    do: {:{}, meta, Enum.map(elems, &resolve_loop_value(&1, var))}

  defp resolve_loop_value(value, _var) when is_list(value),
    do: Enum.map(value, &resolve_loop_value(&1, nil))

  defp resolve_loop_value(value, _var) when is_map(value) do
    Map.new(value, fn {k, v} ->
      {resolve_loop_value(k, nil), resolve_loop_value(v, nil)}
    end)
  end

  defp resolve_loop_value(value, _var), do: value
end

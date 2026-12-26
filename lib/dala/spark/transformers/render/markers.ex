defmodule Dala.Spark.Transformers.Render.Markers do
  @moduledoc false

  # Pure helpers for resolving loop/defui markers at render time.
  # Called by generated render AST (via Dala.Spark.Transformers.Render delegates).

  @doc false
  @spec resolve_loop_refs(term(), term(), String.t()) :: term()
  def resolve_loop_refs(node, var, row_id) when is_map(node) do
    node
    |> Map.put(:id, row_id)
    |> Map.update(:props, %{}, &resolve_loop_props(&1, var))
    |> Map.update(:children, [], fn children ->
      Enum.map(children, &resolve_loop_refs(&1, var, "#{row_id}:c"))
    end)
  end

  def resolve_loop_refs(other, _var, _row_id), do: other

  @doc false
  @spec substitute_markers(term(), map(), map()) :: term()
  def substitute_markers({:dala_ref, ref}, _item, assigns), do: Map.get(assigns, ref)

  def substitute_markers({:loop_ref, _marker, field}, item, _assigns) when is_atom(field),
    do: Map.get(item, field)

  def substitute_markers({:loop_ref, _marker}, item, _assigns), do: item

  def substitute_markers({a, b}, item, assigns),
    do: {substitute_markers(a, item, assigns), substitute_markers(b, item, assigns)}

  def substitute_markers({:{}, meta, elems}, item, assigns),
    do: {:{}, meta, Enum.map(elems, &substitute_markers(&1, item, assigns))}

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

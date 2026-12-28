defmodule Dala.Spark.Transformers.Render.Builder do
  @moduledoc false

  # AST builders for render transformer.
  # Builds quoted node maps from parsed DSL entities.

  alias Dala.Spark.Transformers.Render.Values

  @assigns_var Macro.var(:assigns, nil)

  @struct_to_type (for {name, comp} <- Dala.Ui.Component.components(), into: %{} do
                     struct_module =
                       Module.concat(Dala.Spark.Dsl, Macro.camelize(Atom.to_string(name)))

                     {struct_module, comp.type}
                   end)

  @doc """
  Build quoted AST that evaluates to the list of render nodes for `entities`.

  Public so `Dala.Spark.Dsl.defui/2` can emit local-component functions using
  exactly the same node construction as the generated `render/1`.
  """
  @spec build_nodes_ast([map()]) :: Macro.t()
  def build_nodes_ast([]), do: quote(do: [])

  def build_nodes_ast(entities) when is_list(entities) do
    nodes = Enum.map(entities, &build_node_ast/1)

    quote do
      unquote(nodes)
      |> Enum.flat_map(&List.wrap/1)
    end
  end

  # Unknown components are dropped from the render (verification reports them
  # as compile errors), but the transformer must not crash on the marker.
  defp build_node_ast(%{type: :unknown_component}), do: quote(do: nil)

  # `defui` component — splice the component function's node list at render
  # time. Args were converted to IR at parse time and are evaluated here.
  defp build_node_ast(%{type: :component} = entity) do
    name = Map.fetch!(entity, :name)
    args = entity |> Map.get(:args, []) |> Enum.map(&build_value_ast(&1, nil))
    call_args = [@assigns_var | args]

    target =
      case Map.get(entity, :module) do
        nil -> quote(do: __MODULE__)
        :local -> quote(do: __MODULE__)
        module when is_atom(module) -> module
      end

    quote do
      apply(unquote(target), unquote(name), unquote(call_args))
    end
  end

  defp build_node_ast(%{type: :conditional} = entity) do
    props_ast = build_conditional_props_ast(entity)
    then_ast = build_nodes_ast(Map.get(entity, :then_children, []))
    else_ast = build_nodes_ast(Map.get(entity, :else_children, []))

    quote do
      %{
        type: :conditional,
        props: unquote(props_ast),
        children: [],
        then_children: unquote(then_ast),
        else_children: unquote(else_ast)
      }
    end
  end

  defp build_node_ast(%{type: :list_render} = entity) do
    props_ast = build_list_render_props_ast(entity)
    for_args = Map.get(entity, :for_args)

    quote do
      %{
        type: :list_render,
        props: unquote(props_ast),
        children: [],
        for_args: unquote(Macro.escape(for_args))
      }
    end
  end

  # `for item <- @items, filter, id: key do ... end` — expands at render time.
  # The child AST is emitted inside the row closure so loop variables, outer
  # loop bindings, defui params, and screen refs all resolve at render time.
  defp build_node_ast(%{type: :for} = entity) do
    var = Map.fetch!(entity, :var)
    enum_ast = build_value_ast(Map.fetch!(entity, :enum), nil)
    id_expr = Map.get(entity, :id_expr)
    filters = Map.get(entity, :filters) || []
    children = Map.get(entity, :children, [])

    parent_id_var = Macro.var(:parent_id, nil)
    item_var = Macro.var(var, nil)
    assigns_var = Macro.var(:assigns, nil)

    children_ast = build_nodes_ast(children)
    filter_ast = build_filter_ast(filters)

    key_ast =
      case id_expr do
        nil ->
          nil

        expr ->
          value_ast = build_value_ast(expr, nil)

          quote do
            Dala.Spark.Transformers.Render.Markers.key_string(unquote(value_ast))
          end
      end

    row_id_ast =
      if key_ast do
        quote do
          "#{unquote(parent_id_var)}:item-#{unquote(key_ast)}"
        end
      else
        quote do
          "#{unquote(parent_id_var)}:item-#{:erlang.phash2(unquote(item_var))}"
        end
      end

    row_body_ast =
      quote do
        row_id = unquote(row_id_ast)

        nodes =
          unquote(children_ast)
          |> Enum.flat_map(&List.wrap/1)

        Dala.Spark.Transformers.Render.Markers.tag_row(nodes, row_id)
      end

    body_with_filter =
      if filter_ast do
        quote do
          if unquote(filter_ast) do
            unquote(row_body_ast)
          else
            []
          end
        end
      else
        row_body_ast
      end

    items_fn_ast =
      quote do
        fn unquote(parent_id_var), unquote(item_var), unquote(assigns_var) ->
          _ = unquote(assigns_var)
          _ = unquote(item_var)
          unquote(body_with_filter)
        end
      end

    quote do
      %{
        type: :for,
        props: %{enum: unquote(enum_ast), items_fn: unquote(items_fn_ast)},
        children: []
      }
    end
  end

  defp build_node_ast(entity) do
    type = struct_to_type(entity.__struct__)
    props_ast = build_props_ast(entity)
    children = Map.get(entity, :children, [])
    children_ast = build_nodes_ast(children)

    quote do
      Dala.Ui.Component.build_node(unquote(type), unquote(props_ast), unquote(children_ast))
    end
  end

  defp build_filter_ast([]), do: nil

  defp build_filter_ast(filters) do
    [first | rest] = Enum.map(filters, &build_value_ast(&1, nil))

    Enum.reduce(rest, first, fn right, left ->
      quote do: unquote(left) && unquote(right)
    end)
  end

  # ── Type mapping (dynamic from Component registry) ─────────────────────────

  defp struct_to_type(struct_module) do
    Map.get_lazy(@struct_to_type, struct_module, fn ->
      struct_module
      |> Module.split()
      |> List.last()
      |> Macro.underscore()
      |> String.to_atom()
    end)
  end

  # ── Props building ────────────────────────────────────────────────────────

  defp build_props_ast(entity) do
    struct_module = entity.__struct__

    fields =
      struct_module.__struct__()
      |> Map.from_struct()
      |> Map.keys()
      |> Enum.filter(&(&1 not in [:__spark_metadata__, :children]))

    pairs =
      fields
      |> Enum.filter(&(Map.get(entity, &1) != nil))
      |> Enum.map(fn field ->
        value = Map.get(entity, field)
        key = field
        val_ast = build_value_ast(value, key)
        {key, val_ast}
      end)

    {:%{}, [], pairs}
  end

  defp build_conditional_props_ast(entity) do
    props = Map.get(entity, :props, %{})
    pairs = Enum.map(props, fn {key, value} -> {key, build_value_ast(value, key)} end)
    {:%{}, [], pairs}
  end

  defp build_list_render_props_ast(entity) do
    props =
      entity
      |> Map.get(:props, %{})
      |> Map.drop([:__spark_metadata__])

    pairs = Enum.map(props, fn {key, value} -> {key, build_value_ast(value, key)} end)
    {:%{}, [], pairs}
  end

  defp build_value_ast(value, key), do: Values.build_value_ast(value, key)
end

defmodule Dala.Spark.Transformers.Render.Builder do
  @moduledoc false

  # AST builders for render transformer.
  # Builds quoted node maps from parsed DSL entities.

  alias Dala.Spark.Transformers.Render.Values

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

  defp build_children_ast([]) do
    quote do: []
  end

  # Each element is either a literal node map, nil (unknown component), or —
  # for `defui` components — a runtime expression returning a list of nodes.
  # List.wrap/1 normalises all three (and drops the nils).
  defp build_children_ast(entities) when is_list(entities) do
    nodes = Enum.map(entities, &build_node_ast/1)
    quote do: Enum.flat_map(unquote(nodes), &List.wrap/1)
  end

  # Unknown components are dropped from the render (verification reports them
  # as compile errors), but the transformer must not crash on the marker.
  defp build_node_ast(%{type: :unknown_component}), do: quote(do: nil)

  # `defui` component — splice the local component function's node list at
  # render time. Args were converted at parse time (refs, loop refs, compute).
  defp build_node_ast(%{type: :component} = entity) do
    name = Map.fetch!(entity, :name)
    args = entity |> Map.get(:args, []) |> Enum.map(&build_value_ast(&1, nil))

    quote do
      apply(__MODULE__, unquote(name), [unquote(Macro.var(:assigns, nil)) | unquote(args)])
    end
  end

  defp build_node_ast(%{type: :conditional} = entity) do
    props_ast = build_conditional_props_ast(entity)
    then_ast = build_children_ast(Map.get(entity, :then_children, []))
    else_ast = build_children_ast(Map.get(entity, :else_children, []))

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

  # `for item <- @items, id: item.id do ... end` — expands at render time so
  # each row gets a stable id ("<parent>:item-<key>") for keyed diffing.
  # Children are emitted as code inside the per-item closure so `item`
  # (and `@ref`s) resolve naturally. `defui` components inside the loop are
  # baked as `:deferred_component` markers and applied by the closure, which
  # has both the item and the screen assigns.
  defp build_node_ast(%{type: :for} = entity) do
    var = Map.fetch!(entity, :var)
    enum_ast = Map.fetch!(entity, :enum)
    id_expr = Map.get(entity, :id_expr)
    children_entities = Map.get(entity, :children, [])

    child_nodes =
      Enum.map(children_entities, fn
        %{type: :component} = c ->
          # A runtime call can't be evaluated at transform time — defer it.
          # Args stay as plain values; the surrounding Macro.escape handles
          # embedding, and the per-row substitution matches the raw markers.
          # Defui params can't pass through a loop boundary (the row closure
          # has no scope for them), so reject instead of baking garbage.
          args = Map.get(c, :args, [])

          if contains_defui_arg?(args) do
            raise CompileError,
              description:
                "defui parameters cannot cross into `for` blocks — compute the value before the loop or read it from the item"
          end

          %{
            type: :deferred_component,
            name: Map.fetch!(c, :name),
            args: args
          }

        entity ->
          entity
          |> build_node_ast()
          |> case do
            nil ->
              []

            ast ->
              # build_node_ast returns quoted AST; evaluate it to a concrete node map
              {result, _binding} = Code.eval_quoted(ast, assigns: [], var: nil)
              result
          end
      end)
      |> Enum.flat_map(&List.wrap/1)

    escaped_child_nodes = Macro.escape(child_nodes)

    id_key_ast =
      case id_expr do
        {:loop_ref, ^var, field} ->
          quote do: to_string(Map.get(unquote({var, [], nil}), unquote(field), "nil"))

        _ ->
          nil
      end

    row_body =
      quote do
        unquote(escaped_child_nodes)
        |> Enum.flat_map(fn
          # Deferred defui component: substitute markers against the item and
          # assigns, then call it. __MODULE__ is the screen module here.
          %{type: :deferred_component} = deferred ->
            resolved_args =
              Enum.map(
                deferred.args,
                &Dala.Spark.Transformers.Render.substitute_markers(
                  &1,
                  unquote({var, [], nil}),
                  unquote(Macro.var(:assigns, nil))
                )
              )

            apply(__MODULE__, deferred.name, [unquote(Macro.var(:assigns, nil)) | resolved_args])
            |> Enum.flat_map(&List.wrap/1)
            |> Enum.map(
              &Dala.Spark.Transformers.Render.resolve_loop_refs(
                &1,
                unquote({var, [], nil}),
                row_id
              )
            )

          child ->
            [
              Dala.Spark.Transformers.Render.resolve_loop_refs(
                child,
                unquote({var, [], nil}),
                row_id
              )
            ]
        end)
      end

    children_fn =
      if id_key_ast do
        quote do
          fn parent_id, unquote({var, [], nil}), unquote(Macro.var(:assigns, nil)) ->
            key = unquote(id_key_ast)
            row_id = "#{parent_id}:item-#{key}"
            unquote(row_body)
          end
        end
      else
        quote do
          fn parent_id, unquote({var, [], nil}), unquote(Macro.var(:assigns, nil)) ->
            # No user key — fall back to a content-addressed id, which stays
            # stable across renders of the same data.
            row_id = "#{parent_id}:item-#{:erlang.phash2(unquote({var, [], nil}))}"
            unquote(row_body)
          end
        end
      end

    quote do
      %{
        type: :for,
        props: %{enum: unquote(enum_ast), items_fn: unquote(children_fn)},
        children: []
      }
    end
  end

  defp build_node_ast(entity) do
    type = struct_to_type(entity.__struct__)
    props_ast = build_props_ast(entity)
    children = Map.get(entity, :children, [])
    children_ast = build_children_ast(children)

    quote do
      %{type: unquote(type), props: unquote(props_ast), children: unquote(children_ast)}
    end
  end

  # Deep scan for defui-parameter markers, including ones nested inside event
  # tuples ({:toggle_task, user.id}) and lists/maps.
  defp contains_defui_arg?(value)

  defp contains_defui_arg?({:defui_arg, _}), do: true
  defp contains_defui_arg?({:defui_arg_path, _, _}), do: true

  defp contains_defui_arg?(value) when is_tuple(value) and not is_map(value) do
    value |> Tuple.to_list() |> Enum.any?(&contains_defui_arg?/1)
  end

  defp contains_defui_arg?(value) when is_list(value),
    do: Enum.any?(value, &contains_defui_arg?/1)

  defp contains_defui_arg?(value) when is_map(value),
    do: Enum.any?(Map.values(value), &contains_defui_arg?/1)

  defp contains_defui_arg?(_), do: false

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

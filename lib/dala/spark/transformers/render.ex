defmodule Dala.Spark.Transformers.Render do
  @moduledoc """
  Spark transformer that generates the `render/1` function from DSL entities.

  Walks the entity tree (screen → container children → leaves) and produces
  a `render/1` that builds the same node maps `Dala.Ui.Widgets` functions return:

      %{type: :column, props: %{...}, children: [...]}

  Container entities carry a `:children` field populated by Spark's
  `recursive_as` mechanism. Leaf entities have no children.

  Type mapping is derived dynamically from `Dala.Ui.Component` registry at
  compile time — when a component is added to the registry, the DSL render
  transformer picks it up automatically.
  """

  use Spark.Dsl.Transformer

  # Regex compiled at runtime to avoid OTP 28 compile-time literal issue
  # (AGENTS.md rule #9).
  @at_ref_regex Regex.compile!("@([a-zA-Z_]\\w*(?:\\.[a-zA-Z_]\\w*)*)")

  @impl true
  def transform(dsl_state) do
    entities = Spark.Dsl.Transformer.get_entities(dsl_state, [:screen])
    attributes = Spark.Dsl.Transformer.get_entities(dsl_state, [:attributes])

    warn_undeclared_refs(dsl_state, entities, attributes)

    case entities do
      [] ->
        {:ok, dsl_state}

      screen_entities ->
        render_ast = Dala.Spark.Transformers.Render.Builder.build_nodes_ast(screen_entities)
        computed_ast = build_computed_ast(attributes)

        assigns_var = Macro.var(:assigns, nil)

        render_fn =
          quote do
            def render(unquote(assigns_var)) do
              _ = unquote(assigns_var)
              unquote_splicing(computed_ast)
              unquote(render_ast)
            end
          end

        {:ok, Spark.Dsl.Transformer.eval(dsl_state, [], render_fn)}
    end
  end

  defp build_computed_ast(attributes) do
    attributes
    |> Enum.filter(&Map.has_key?(&1, :fun))
    |> Enum.map(fn computed ->
      name = Map.fetch!(computed, :name)
      fun = Map.fetch!(computed, :fun)
      assigns_var = Macro.var(:assigns, nil)

      quote do
        unquote(assigns_var) =
          Map.put(
            unquote(assigns_var),
            unquote(name),
            Dala.Renderer.resolve_prop(unquote(fun), unquote(assigns_var))
          )
      end
    end)
  end

  # A typo'd @ref silently renders as "" — compare every ref against the
  # declared attributes (plus framework-provided refs) and warn at compile time.
  @framework_refs MapSet.new([:safe_area])

  defp warn_undeclared_refs(dsl_state, entities, attributes) do
    declared =
      attributes
      |> Enum.map(& &1.name)
      |> MapSet.new()
      |> MapSet.union(@framework_refs)

    module = Spark.Dsl.Transformer.get_persisted(dsl_state, :module)

    entities
    |> collect_refs([])
    |> Enum.reject(fn {ref, _line} -> MapSet.member?(declared, ref) end)
    |> Enum.uniq()
    |> Enum.each(fn {ref, line} ->
      known = Enum.map_join(MapSet.to_list(declared), ", ", &":#{&1}")

      IO.write(
        :standard_error,
        "warning: @#{ref} is not a declared attribute — declare it in `attributes do` " <>
          "or it renders empty. Declared: #{known}\n" <>
          if(module, do: "  #{inspect(module)}:#{line}\n", else: "")
      )
    end)
  end

  defp collect_refs(values, acc) when is_list(values),
    do: Enum.reduce(values, acc, &collect_refs(&1, &2))

  defp collect_refs(entity, acc) when is_map(entity) and not is_struct(entity) do
    line = entity |> Map.get(:__spark_metadata__) |> anno_line()

    entity
    |> Map.drop([:__spark_metadata__])
    |> Map.values()
    |> collect_refs(acc, line)
  end

  defp collect_refs(entity, acc) when is_struct(entity) do
    line = entity |> Map.get(:__spark_metadata__) |> anno_line()

    entity
    |> Map.from_struct()
    |> Map.drop([:__spark_metadata__])
    |> Map.values()
    |> collect_refs(acc, line)
  end

  defp collect_refs(values, acc, line) when is_list(values),
    do: Enum.reduce(values, acc, &collect_refs(&1, &2, line))

  defp collect_refs(value, acc, line) when is_map(value),
    do: value |> Map.to_list() |> collect_refs(acc, line)

  defp collect_refs({:dala_ref, [root | _rest]}, acc, line) when is_atom(root),
    do: [{root, line} | acc]

  defp collect_refs({:dala_ref, name}, acc, line) when is_atom(name),
    do: [{name, line} | acc]

  defp collect_refs({:loop_ref, _, _} = _marker, acc, _line), do: acc
  defp collect_refs({:loop_ref, _} = _marker, acc, _line), do: acc
  defp collect_refs({:defui_arg, _} = _marker, acc, _line), do: acc
  defp collect_refs({:defui_arg_path, _, _} = _marker, acc, _line), do: acc
  defp collect_refs({:op, _op, args}, acc, line), do: collect_refs(args, acc, line)
  defp collect_refs({:map_ir, pairs}, acc, line), do: collect_refs(pairs, acc, line)
  defp collect_refs({a, b}, acc, line), do: collect_refs([a, b], acc, line)
  defp collect_refs({:{}, _meta, elems}, acc, line), do: collect_refs(elems, acc, line)

  # Generic AST expression node (ref-bearing expression). Walk form and args so
  # undeclared @ref warnings still fire inside expressions.
  defp collect_refs({form, meta, args}, acc, line) when is_list(meta) and is_list(args) do
    acc
    |> then(&collect_refs(form, &1, line))
    |> then(&collect_refs(args, &1, line))
  end

  defp collect_refs(value, acc, line) when is_binary(value) do
    matches =
      Regex.scan(@at_ref_regex, value, capture: :all_but_first)
      |> List.flatten()
      |> Enum.map(fn ref -> ref |> String.split(".") |> hd() |> String.to_atom() end)

    Enum.map(matches, &{&1, line}) ++ acc
  end

  # compute fns are opaque AST here — refs inside them can't be checked
  # statically; skip tuples that aren't our simple markers.
  defp collect_refs(_other, acc, _line), do: acc

  defp anno_line(%{anno: [{:line, line} | _]}) when is_integer(line), do: line
  defp anno_line(%{anno: line}) when is_integer(line), do: line
  defp anno_line(_), do: 0

  # ── Public API / delegates ────────────────────────────────────────────────

  @doc """
  Build quoted AST that evaluates to the list of render nodes for `entities`.

  Public so `Dala.Spark.Dsl.defui/2` can emit local-component functions using
  exactly the same node construction as the generated `render/1`.
  """
  @spec build_nodes_ast([map()]) :: Macro.t()
  defdelegate build_nodes_ast(entities), to: Dala.Spark.Transformers.Render.Builder

  @doc false
  defdelegate resolve_loop_refs(node, var, row_id), to: Dala.Spark.Transformers.Render.Markers

  @doc false
  defdelegate substitute_markers(value, item, assigns), to: Dala.Spark.Transformers.Render.Markers
end

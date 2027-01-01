defmodule Dala.Spark.DslCompileHook do
  @moduledoc """
  Compile-time hook that verifies DSL definitions when screen modules are compiled.

  This module is used via `@before_compile` in `Dala.Spark.Dsl` and runs
  verification on the module's DSL state after all transformers have completed.
  Warnings are printed to the compiler output.
  """

  @doc """
  Called automatically by the `@before_compile` mechanism.
  """
  defmacro __before_compile__(env) do
    module = env.module

    if Module.get_attribute(module, :__dala_dsl__) do
      verify_and_warn(module, env)
    end

    local_defs = local_defui_entries(module)

    if Module.get_attribute(module, :__dala_dsl__) == true or local_defs != [] do
      screen_calls =
        if Module.get_attribute(module, :__dala_dsl__) do
          module
          |> Module.get_attribute(:__dala_dsl_entities__)
          |> Dala.Spark.Dsl.component_calls()
        else
          []
        end

      defui_calls =
        local_defs
        |> Enum.flat_map(fn entry -> Map.get(entry, :calls, []) end)

      validate_component_calls!(module, env, screen_calls ++ defui_calls, local_defs)
    end

    defui_fun =
      if local_defs != [] do
        metadata =
          Enum.map(local_defs, fn entry ->
            Map.take(entry, [:name, :arity, :handlers, :file, :line])
          end)

        quote do
          @doc false
          def __dala_defui__ do
            unquote(Macro.escape(metadata))
          end
        end
      else
        quote do
        end
      end

    quote do
      unquote(defui_fun)
    end
  end

  defp local_defui_entries(module) do
    module
    |> Module.get_attribute(:__dala_defui_defs__)
    |> List.wrap()
    |> Enum.reverse()
  end

  @doc false
  @spec validate_component_calls!(module(), Macro.Env.t(), [map()], [map()]) :: :ok
  def validate_component_calls!(module, env, calls, local_defs) do
    local_map = Map.new(local_defs, fn entry -> {entry.name, entry} end)
    imported = imported_components(module, env)

    Enum.each(calls, fn call ->
      validate_call!(module, env, call, local_map, imported)
    end)

    :ok
  end

  defp imported_components(module, env) do
    module
    |> Module.get_attribute(:__dala_components__)
    |> List.wrap()
    |> Enum.reduce(%{}, fn comp_mod, acc ->
      case Code.ensure_compiled(comp_mod) do
        {:module, _} ->
          if function_exported?(comp_mod, :__dala_defui__, 0) do
            comp_mod.__dala_defui__()
            |> Enum.reduce(acc, fn entry, acc2 ->
              entry =
                if is_map(entry) do
                  entry
                else
                  %{name: elem(entry, 0), arity: elem(entry, 1), handlers: []}
                end

              name = Map.get(entry, :name)
              Map.put(acc2, name, Map.put_new(entry, :module, comp_mod))
            end)
          else
            raise CompileError,
              file: env.file,
              line: env.line,
              description:
                "#{inspect(comp_mod)} is not a reusable component module (missing __dala_defui__/0)"
          end

        {:error, reason} ->
          raise CompileError,
            file: env.file,
            line: env.line,
            description:
              "could not load component module #{inspect(comp_mod)}: #{inspect(reason)}"
      end
    end)
  end

  defp validate_call!(module, env, call, local_map, imported) do
    call_module = Map.get(call, :module)

    {entry, target_module} =
      cond do
        call_module in [nil, :local] ->
          {Map.get(local_map, call.name), module}

        is_atom(call_module) ->
          {Map.get(imported, call.name), call_module}

        true ->
          {nil, call_module}
      end

    cond do
      entry == nil ->
        valid_names =
          (Map.keys(Dala.Ui.Component.components()) ++
             Map.keys(local_map) ++ Map.keys(imported))
          |> Enum.uniq()

        suggestion = Dala.Spark.DslVerifier.closest_match(call.name, valid_names)
        hint = if suggestion, do: " Did you mean :#{suggestion}?", else: ""

        raise CompileError,
          file: env.file,
          line: call.line,
          description:
            "Unknown component :#{call.name}.#{hint} Run `mix dala.verify --components` to see all available components."

      call.arity != Map.get(entry, :arity, 0) ->
        raise CompileError,
          file: env.file,
          line: call.line,
          description:
            "#{inspect(target_module)}.#{call.name}/#{Map.get(entry, :arity, 0) + 1} called with #{call.arity} argument(s)"

      Map.get(call, :has_block?, false) ->
        raise CompileError,
          file: env.file,
          line: call.line,
          description:
            "defui component #{call.name} takes positional arguments only — no do-blocks or keyword options"

      true ->
        :ok
    end
  end

  defp verify_and_warn(module, env) do
    # Gather DSL info from module attributes
    entities = Module.get_attribute(module, :__dala_dsl_entities__) || []
    attributes = Module.get_attribute(module, :__dala_dsl_attributes__) || []

    # Clause heads can't be extracted mid-compilation; handler checks run at
    # runtime verification instead (see DslVerifier.defined_handlers/1).
    warnings =
      Dala.Spark.DslVerifier.verify_from_raw(module, entities, attributes, :not_available)
      |> Enum.map(fn w ->
        w
        |> Map.put_new(:file, env.file)
        |> Map.put(:file, w[:file] || env.file)
        |> Map.put_new(:screen, infer_screen_name(module))
      end)

    if warnings != [] do
      Enum.each(warnings, fn w ->
        w = Map.put(w, :file, w[:file] || env.file)
        w_line = if w.line > 0, do: w.line, else: env.line
        severity = if w.type == :error, do: "error", else: "warning"
        location = "#{w[:file] || env.file}:#{w_line}"
        path = if w[:path], do: "\n  path: #{w[:path]}", else: ""
        hint = if w[:hint], do: "\n  hint: #{w[:hint]}", else: ""
        screen = if w[:screen], do: " screen=#{inspect(w[:screen])}", else: ""

        IO.write(
          :standard_error,
          "#{severity}: [Dala DSL] #{w.message}#{path}#{hint}\n  module: #{inspect(module)}#{screen}\n  #{location}\n"
        )

        if w.type == :error do
          raise CompileError,
            file: w[:file] || env.file,
            line: w_line,
            description: format_compile_error_description(w)
        end
      end)
    end
  end

  defp format_compile_error_description(w) do
    base = w.message
    parts = [base]
    parts = if w[:path], do: parts ++ ["Path: #{w[:path]}"], else: parts
    parts = if w[:hint], do: parts ++ ["Hint: #{w[:hint]}"], else: parts
    Enum.join(parts, "\n")
  end

  defp infer_screen_name(module) when is_atom(module) do
    module
    |> Module.split()
    |> List.last()
    |> String.replace(~r/(Screen|View|Page)$/, "")
    |> Macro.underscore()
    |> String.to_atom()
  rescue
    _ -> nil
  end
end

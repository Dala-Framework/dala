defmodule Dala.Spark.Components do
  @moduledoc """
  Define reusable `defui` components that can be shared across screens.

  A component module defines one or more `defui` fragments and exports
  metadata for the screen DSL to validate call sites and event handlers:

      defmodule MyApp.Components do
        use Dala.Spark.Components

        defui stat_card(label, value) do
          card padding: 16 do
            column gap: 4 do
              text label, variant: :caption
              text value, variant: :title
            end
          end
        end
      end

      defmodule MyApp.DashboardScreen do
        use Dala.Spark.Dsl, components: [MyApp.Components]

        screen name: :dashboard do
          stat_card("Revenue", "$12.4k")
        end
      end

  Component modules may themselves import other component modules with
  `use Dala.Spark.Components, components: [...]`. Circular imports are rejected
  at compile time.
  """

  defmacro __using__(opts) do
    caller_env = __CALLER__
    caller_module = caller_env.module

    components =
      case opts do
        opts when is_list(opts) ->
          opts
          |> Keyword.get(:components, [])
          |> List.wrap()
          |> Enum.map(fn comp ->
            expanded = Macro.expand(comp, caller_env)
            if is_atom(expanded), do: expanded, else: comp
          end)

        _ ->
          []
      end

    Module.register_attribute(caller_module, :__dala_components__, persist: false)
    Module.put_attribute(caller_module, :__dala_components__, components)

    Module.register_attribute(caller_module, :__dala_defui_defs__,
      accumulate: true,
      persist: false
    )

    ensure_no_cycle!(caller_module, components, caller_env, [])

    quote do
      require Dala.Spark.Dsl
      import Dala.Spark.Dsl, only: [defui: 2]
      @before_compile Dala.Spark.Components
    end
  end

  defmacro __before_compile__(env) do
    module = env.module

    local_defs =
      module
      |> Module.get_attribute(:__dala_defui_defs__)
      |> List.wrap()
      |> Enum.reverse()

    calls =
      local_defs
      |> Enum.flat_map(fn entry -> Map.get(entry, :calls, []) end)

    Dala.Spark.DslCompileHook.validate_component_calls!(module, env, calls, local_defs)

    imports = Module.get_attribute(module, :__dala_components__) || []

    metadata =
      Enum.map(local_defs, fn entry ->
        Map.take(entry, [:name, :arity, :handlers, :file, :line])
      end)

    quote do
      @doc false
      def __dala_component_imports__, do: unquote(Macro.escape(imports))

      @doc false
      def __dala_defui__, do: unquote(Macro.escape(metadata))
    end
  end

  defp ensure_no_cycle!(module, imports, env, chain) do
    Enum.each(imports, fn comp_mod ->
      cond do
        comp_mod == module ->
          cycle = Enum.reverse([module | chain]) |> Enum.map_join(" -> ", &inspect/1)

          raise CompileError,
            file: env.file,
            line: env.line,
            description: "circular component imports: #{cycle}"

        not is_atom(comp_mod) ->
          raise CompileError,
            file: env.file,
            line: env.line,
            description: "component modules must be module aliases, got: #{inspect(comp_mod)}"

        true ->
          case Code.ensure_compiled(comp_mod) do
            {:module, _} ->
              nested =
                if function_exported?(comp_mod, :__dala_component_imports__, 0) do
                  comp_mod.__dala_component_imports__()
                else
                  []
                end

              ensure_no_cycle!(module, nested, env, [comp_mod | chain])

            {:error, _reason} ->
              :ok
          end
      end
    end)
  end
end

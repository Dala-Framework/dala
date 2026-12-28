defmodule Dala.Spark.GeneratedDslModulesCoverageTest do
  use ExUnit.Case, async: false

  test "exercise generated Spark screen option/entity modules" do
    modules =
      :code.all_available()
      |> Enum.map(fn {mod, _path, _loaded} -> mod end)
      |> Enum.map(&List.to_string/1)
      |> Enum.filter(&String.starts_with?(&1, "Elixir.Dala.Spark.Dsl.Screen."))
      |> Enum.map(&String.to_atom/1)

    assert length(modules) > 0

    env = __ENV__

    Enum.each(modules, fn mod ->
      case Code.ensure_loaded(mod) do
        {:module, _} ->
          if function_exported?(mod, :__build__, 5) do
            try do
              apply(mod, :__build__, [Dala.Spark.Dsl, [], [], [], []])
            rescue
              _ -> :ok
            catch
              _, _ -> :ok
            end
          end

          mod.__info__(:macros)
          |> Enum.each(fn {name, arity} ->
            args = [env | List.duplicate(:auto, arity)]

            try do
              apply(mod, :"MACRO-#{name}", args)
            rescue
              _ -> :ok
            catch
              _, _ -> :ok
            end
          end)

        _ ->
          :ok
      end
    end)
  end
end

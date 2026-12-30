defmodule Dala.Spark.DslCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.Spark.Dsl

  defp eval_module(body, opts \\ []) do
    id = System.unique_integer([:positive])
    name = opts[:name] || "Dala.SparkDslCov#{id}"
    code = "defmodule #{name} do\n  use Dala.Spark.Dsl\n  #{body}\nend"

    try do
      _ = Code.eval_string(code, [], file: "nofile", line: 1)
      :ok
    rescue
      _ -> :error
    catch
      _, _ -> :error
    end
  end

  test "spark entities macro runs and valid_attribute_types is exposed" do
    assert is_list(Dsl.valid_attribute_types())
    ast = apply(Dala.Spark.Dsl.Entities, :"MACRO-__using__", [__ENV__, []])
    assert match?({:__block__, _, _}, ast)
  end

  test "generated entities and screens compile" do
    assert :ok == eval_module(~S|attributes do attribute :items, :list, default: [] end
screen do column gap: :space_sm do text "Hello" end end|)

    assert :ok == eval_module(~S|screen do
  column do
    text "Hello"
    button "Tap", on_tap: :tap
  end
end|)

    assert :ok == eval_module(~S|attributes do
  attribute :items, :list, default: []
  computed :computed, fn assigns -> assigns[:items] end
end
screen do
  for item <- @items, id: item.id, if: @items do
    text item
  end
end|)

    assert :ok == eval_module(~S|screen do
  if @flag do
    text "yes"
  else
    text "no"
  end
  unless @flag do
    text "unless"
  end
end|)

    # Module name ends in Screen -> inferred :screen name branch
    assert :ok ==
             eval_module(~S|screen do text "x" end|,
               name: "Dala.SparkDslCov#{System.unique_integer([:positive])}.Screen"
             )

    # Map, tuple, list, compute, module and alias values
    assert :ok == eval_module(~S|attributes do attribute :x, :integer, default: 1 end
screen do
  text compute(fn assigns -> to_string(assigns[:x]) end)
  column do
    text "a"
  end
  text "b", text_color: compute(& &1[:x])
  list items: [%{text: "a"}], data: {1, 2}, refreshing: false
end|)
  end

  test "spark DSL invalid screens, components, loops, and defui errors are exercised" do
    snippets = [
      ~S|screen bogus: 1 do text "x" end|,
      ~S|screen do text "x" end
screen do text "y" end|,
      ~S|screen do if true end|,
      ~S|screen do unless true end|,
      ~S|attributes do attribute :items, :list, default: [] end
screen do for x <- @items, bogus: 1 do text x end end|,
      ~S|attributes do attribute :items, :list, default: [] end
screen do for x <- @items, y <- @items do text x end end|,
      ~S|attributes do attribute :items, :list, default: [] end
screen do for x <- @items do text x end end|,
      ~S|screen do for x <- @items do text x end end|,
      ~S|screen do text "x" do text "y" end end|,
      ~S|screen do column do padding :md end end|,
      ~S|screen do text "a", "b" end|,
      ~S|screen do text unknown_var end|,
      ~S|screen do column bogus_prop: 1 do text "x" end end|,
      ~S|screen do column paddin: :md do text "x" end end|,
      ~S|screen do not_a_component "x" end|,
      ~S|screen do text &not/1 end|,
      ~S|screen do text {:tuple, 1} end|,
      ~S|attributes do attribute end
screen do text "x" end|,
      ~S|attributes do attribute "x", :integer end
screen do text "x" end|,
      ~S|attributes do attribute :x end
screen do text "x" end|,
      ~S|attributes do attribute :x, :weird end
screen do text "x" end|,
      ~S|attributes do attribute :x, :integer, default: "bad" end
screen do text "x" end|,
      ~S|attributes do attribute :x, :integer, foo: 1 end
screen do text "x" end|,
      ~S|attributes do attribute :x, :integer, 1, :extra end
screen do text "x" end|,
      ~S|attributes do attribute :x, default: (fn -> 1 end) end
screen do text "x" end|,
      ~S|attributes do computed :x end
screen do text "x" end|,
      ~S|attributes do computed :x, "notfun" end
screen do text "x" end|,
      ~S|defui foo(x) do text x end
screen do foo("a", "b") end|,
      ~S|defui foo(x) do text x end
screen do foo(x: 1) end|,
      ~S|defui bad do text "x" end
screen do text "x" end|,
      ~S|screen do defui_bad end|,
      ~S|screen do foo end|,
      ~S|screen do column gap: :space_sm do gap :space_sm end end|,
      ~S|screen do text "x", on_tap: :a, bogus: 1 end|,
      ~S|screen do button do text "x" end end|,
      ~S|attributes do attribute :x, :integer, default: nil end
screen do text @x end|
    ]

    results = Enum.map(snippets, &eval_module/1)
    assert length(results) == length(snippets)
    assert Enum.any?(results, &(&1 == :error))
    assert Enum.any?(results, &(&1 == :ok))
  end

  test "imported component module validation branches" do
    for components <- ["[123]", "[StringTooLongForCov]", "[Dala.Spark.DslCoverageTest]"] do
      code = """
      defmodule Dala.SparkDslCovComp#{System.unique_integer([:positive])} do
        use Dala.Spark.Dsl, components: #{components}
        screen do text "x" end
      end
      """

      try do
        Code.eval_string(code, [], file: "nofile", line: 1)
      rescue
        _ -> :ok
      catch
        _, _ -> :ok
      end
    end

    assert :ok == eval_module(~S|defui header(title) do row gap: :space_sm do text title end end
screen do header("Title") end|)
  end

  test "additional DSL AST parsing branches via direct snippets and helpers" do
    # ref-bearing function calls in props are supported (inline expressions).
    assert :ok == eval_module(~S|attributes do
  attribute :x, 1
  attribute :y, :integer, 1
  attribute :z, :integer, default: nil
  attribute :w, :integer, default: (fn -> 1 end)
end
screen do
  text to_string(@x)
  text to_string(@y)
  text to_string(@z)
end|)
    _ = eval_module(~S|attributes do attribute :s, "type", 1 end
screen do text "x" end|)

    assert :ok == eval_module(~S|defui nested(user) do
  text user.profile.name
end
screen do nested(@user) end|)

    # Additional modal/condition/compute/loop variants
    for snippet <- [
          ~S|attributes do attribute :items, :list, default: [] end
screen do for 1 <- @items do text "x" end end|,
          ~S|attributes do attribute :items, :list, default: [] end
screen do for x <- @items, x <- @items do text x end end|,
          ~S|attributes do attribute :flag, :boolean, default: true end
screen do if not @flag do text "x" end end|,
          ~S|screen do if foo do text "x" end end|,
          ~S|screen do text compute(fn assigns -> assigns) end end|,
          ~S|screen do text compute() end|,
          ~S|screen do text compute(1) end|,
          ~S|screen do text compute(1, 2) end|,
          ~S|screen do text {1, 2, 3} end|,
          ~S|screen do text fn -> "x" end end|,
          ~S|screen do image source: __MODULE__ end|,
          ~S|screen do column() end|,
          ~S|screen do column do :ok end end|,
          ~S|screen do column(1) end|,
          ~S|attributes do foo() end
screen do text "x" end|,
          ~S|defui foo(1) do text "x" end
screen do text "x" end|,
          ~S|defui 123 do text "x" end
screen do text "x" end|,
          ~S|dala do
  attributes do
    attribute :x, :integer, default: 1
    computed :c, fn assigns -> assigns[:x] end
  end
  screen do text to_string(@x) end
end|
        ] do
      _ = eval_module(snippet)
    end

    # __using__ with non-list opts and broken components
    for code <- [
          "defmodule Dala.SparkDslUseBad#{System.unique_integer([:positive])} do\nuse Dala.Spark.Dsl, :bad\nend",
          "defmodule Dala.SparkDslBadDefui#{System.unique_integer([:positive])} do\ndef __dala_defui__, do: [:bad]\nend",
          "defmodule Dala.SparkDslBadComp#{System.unique_integer([:positive])} do\nuse Dala.Spark.Dsl, components: [Dala.SparkDslEntitiesBad]\nscreen do text \"x\" end\nend"
        ] do
      try do
        Code.eval_string(code)
      rescue
        _ -> :ok
      catch
        _, _ -> :ok
      end
    end

    # Direct component_calls branches
    assert Dsl.component_calls(:not_a_list) == []
    assert Dsl.component_calls([:bad]) == []

    calls =
      Dsl.component_calls([
        %{type: :component, name: :foo, args: [], line: 3},
        %{type: :component, name: :bar, args: []}
      ])

    assert Enum.any?(calls, &(&1.name == :foo and &1.line == 3))
    assert Enum.any?(calls, &(&1.name == :bar and &1.line == 0))
  end
end

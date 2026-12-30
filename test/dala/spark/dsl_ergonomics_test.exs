defmodule Dala.Spark.DslErgonomicsTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  defmodule DottedRefScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:user, :map, default: %{name: "Ann", profile: %{city: "Hanoi"}})
      attribute(:empty, :map)
    end

    defui user_name(user) do
      text(user.name)
    end

    screen name: :dotted_refs do
      column do
        text("Hi @user.name")
        text("City: @user.profile.city")
        text("Nil: @empty.missing")
        text(text: @user.name)
        user_name(@user)
      end
    end
  end

  defmodule ForRenderTimeScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:name, :string, default: "Ann")
      attribute(:flag, :boolean, default: true)
      attribute(:items, :list, default: [%{id: 1, done: true}, %{id: 2, done: false}])
    end

    screen name: :for_render_time do
      column do
        for item <- @items, id: item.id do
          text("hi @name")

          if item.done do
            text("done")
          end

          if @flag do
            text("flagged")
          end
        end
      end
    end
  end

  defmodule NestedLoopScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:groups, :list, default: [])
    end

    screen name: :nested_loops do
      column do
        for group <- @groups do
          column(gap: 4) do
            for item <- group.items do
              text(item.n)
              text(group.name)
              text(item.user.name)
            end
          end
        end
      end
    end
  end

  defmodule ConditionScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:count, :integer, default: 0)
      attribute(:loading, :boolean, default: false)
      attribute(:error, :boolean, default: false)
      attribute(:threshold, :integer, default: 2)
      attribute(:items, :list, default: [%{id: 1, score: 1}, %{id: 2, score: 3}])
    end

    screen name: :conditions do
      column do
        if @count > 0 do
          text("positive")
        end

        unless @loading or @error do
          button("Reload", on_tap: :reload)
        end

        for item <- @items, item.score >= @threshold do
          text(item.score)
        end
      end
    end

    def handle_event(:reload, _params, socket), do: {:noreply, socket}
  end

  defmodule FilterLoopScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:items, :list, default: [])
      attribute(:min_score, :integer, default: 0)
    end

    screen name: :filter_loop do
      column do
        for item <- @items, item.score >= @min_score do
          text(item.label)
        end
      end
    end
  end

  defmodule LoopFeaturesScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:items, :list, default: [])
      attribute(:selected, :string, default: "picked")
    end

    screen name: :loop_features do
      column do
        for item <- @items, id: item.meta.id do
          text(item.label)
        end

        for item <- @items, id: @selected do
          text(item.label)
        end

        for item <- @items, id: compute(fn assigns -> assigns[:selected] end) do
          text(item.label)
        end
      end
    end
  end

  defmodule RowIdsScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:items, :list, default: [])
    end

    screen name: :row_ids do
      column do
        for item <- @items, id: item.id do
          row do
            text(item.a)
            text(item.b)
          end
        end
      end
    end
  end

  defmodule CaptureScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:count, :integer, default: 0)
    end

    def format_count(assigns), do: "n=#{assigns[:count]}"

    screen name: :capture do
      column do
        text(text: compute(&format_count/1))
        text(text: compute(&Dala.Spark.DslErgonomicsTest.remote_size/1))
        native_view(MyApp.Chart, id: :revenue)
      end
    end
  end

  def remote_size(assigns), do: "size=#{map_size(assigns)}"

  defp render(mod, assigns) do
    {:ok, socket} = mod.mount(%{}, %{}, Dala.Socket.new(mod))
    socket = Dala.Socket.assign(socket, assigns)

    tree =
      mod.render(socket.assigns)
      |> Dala.Ui.List.expand(%{}, self(), socket.assigns)

    {tree, socket.assigns}
  end

  defp all_nodes(node) when is_map(node) and not is_struct(node) do
    children =
      Map.get(node, :children, []) ++
        Map.get(node, :then_children, []) ++
        Map.get(node, :else_children, [])

    [node | Enum.flat_map(children, &all_nodes/1)]
  end

  defp all_nodes(list) when is_list(list), do: Enum.flat_map(list, &all_nodes/1)
  defp all_nodes(_), do: []

  defp texts(tree) do
    tree
    |> all_nodes()
    |> Enum.flat_map(fn
      %{type: :text, props: %{text: text}} -> [text]
      _ -> []
    end)
  end

  describe "dotted references (1.2)" do
    test "bare prop refs, interpolated refs, nil-safe paths, and defui param paths resolve" do
      {tree, assigns} = render(DottedRefScreen, %{})

      assert Enum.any?(all_nodes(tree), &(&1.type == :text and &1.props.text == "Hi Ann"))
      assert "City: Hanoi" in texts(tree)
      assert "Nil: " in texts(tree)
      assert Enum.any?(all_nodes(tree), &(&1.type == :text and &1.props.text == "Ann"))
      assert Enum.count(all_nodes(tree), &(&1.type == :text and &1.props.text == "Ann")) == 2

      {tree2, _} = render(DottedRefScreen, %{user: %{name: "Bob", profile: %{city: "Da Nang"}}})
      assert "Hi Bob" in texts(tree2)
      # Defui param receives the :user value; its name path must track reassigns.
      {tree3, _} = render(DottedRefScreen, %{user: %{name: "Bob", profile: %{city: "Da Nang"}}})
      assert "Bob" in texts(tree3)
      assert assigns.user.name == "Ann"
    end

    test "undeclared reference root warns" do
      output =
        capture_io(:stderr, fn ->
          Code.compile_string(
            """
            defmodule DslErgonomicsUndeclaredRefScreen do
              use Dala.Spark.Dsl
              attributes do
                attribute :user, :map, default: %{name: "A"}
              end
              screen name: :undeclared_ref do
                text "Hi @missing.field"
              end
            end
            """,
            "dsl_ergonomics_undeclared_ref.ex"
          )
        end)

      assert output =~ "@missing is not a declared attribute"
    end
  end

  describe "render-time loops (1.3)" do
    test "refs and conditionals inside loops use current assigns per row" do
      {tree, _} = render(ForRenderTimeScreen, %{name: "Bob", flag: false})
      node_texts = texts(tree)

      assert Enum.count(node_texts, &(&1 == "hi Bob")) == 2
      assert "done" in node_texts
      refute "flagged" in node_texts

      {tree2, _} = render(ForRenderTimeScreen, %{name: "Ann", flag: true})
      node_texts2 = texts(tree2)
      assert Enum.count(node_texts2, &(&1 == "hi Ann")) == 2
      assert Enum.count(node_texts2, &(&1 == "flagged")) == 2
    end

    test "nested loops capture outer variables and nested fields" do
      groups = [
        %{name: "G1", items: [%{n: "a", user: %{name: "Ann"}}, %{n: "b", user: %{name: "Bob"}}]},
        %{name: "G2", items: [%{n: "c", user: %{name: "Cid"}}]}
      ]

      {tree, _} = render(NestedLoopScreen, %{groups: groups})
      node_texts = texts(tree)

      assert "a" in node_texts
      assert "b" in node_texts
      assert "c" in node_texts
      assert "G1" in node_texts
      assert "G2" in node_texts
      assert "Ann" in node_texts
      assert "Bob" in node_texts
      assert "Cid" in node_texts
    end
  end

  describe "condition expressions (1.4)" do
    test "comparison, boolean combinations, and loop comparisons evaluate" do
      {tree, _} = render(ConditionScreen, %{count: 0, loading: false, error: false})
      refute "positive" in texts(tree)
      assert Enum.any?(all_nodes(tree), &(&1.type == :button and &1.props.text == "Reload"))
      # threshold 2: only score 3 passes
      assert 3 in texts(tree)
      refute 1 in texts(tree)

      {tree2, _} = render(ConditionScreen, %{count: 5, loading: true, error: false})
      assert "positive" in texts(tree2)
      refute Enum.any?(all_nodes(tree2), &(&1.type == :button and &1.props.text == "Reload"))

      {tree3, _} = render(ConditionScreen, %{threshold: 1})
      assert 1 in texts(tree3)
      assert 3 in texts(tree3)
    end

    test "unsupported ref-free condition expressions fail with compute guidance and a line" do
      error =
        assert_raise CompileError, fn ->
          Code.compile_string(
            """
            defmodule DslErgonomicsBadConditionScreen do
              use Dala.Spark.Dsl
              attributes do
                attribute :x, :map, default: %{}
              end
              screen name: :bad_condition do
                if String.upcase("x") == "Y" do
                  text "nope"
                end
              end
            end
            """,
            "dsl_ergonomics_bad_condition.ex"
          )
        end

      message = Exception.message(error)
      assert message =~ "compute"
      assert error.line > 0
    end
  end

  describe "loop filters and keys (1.5)" do
    test "filters omit non-matching rows and react to assigns" do
      items = [
        %{label: "low", score: 1, meta: %{id: "m1"}},
        %{label: "high", score: 5, meta: %{id: "m2"}}
      ]

      {tree, _} = render(FilterLoopScreen, %{items: items, min_score: 3})
      node_texts = texts(tree)
      assert "high" in node_texts
      refute "low" in node_texts

      {tree2, _} = render(FilterLoopScreen, %{items: items, min_score: 0})
      assert "low" in texts(tree2)
      assert "high" in texts(tree2)
    end

    test "key expressions use nested paths, refs, and compute" do
      items = [
        %{label: "one", score: 1, meta: %{id: "m1"}},
        %{label: "two", score: 2, meta: %{id: "m2"}}
      ]

      {tree, _} = render(LoopFeaturesScreen, %{items: items, selected: "picked"})
      ids = tree |> all_nodes() |> Enum.map(&Map.get(&1, :id)) |> Enum.reject(&is_nil/1)

      assert "for:item-m1" in ids
      assert "for:item-m2" in ids
      assert "for:item-picked" in ids
    end

    test "multiple generators fail compilation with a nesting hint" do
      error =
        assert_raise CompileError, fn ->
          Code.compile_string(
            """
            defmodule DslErgonomicsMultiGeneratorScreen do
              use Dala.Spark.Dsl
              attributes do
                attribute :a, :list, default: []
                attribute :b, :list, default: []
              end
              screen name: :multi_gen do
                for x <- @a, y <- @b do
                  text x
                end
              end
            end
            """,
            "dsl_ergonomics_multi_gen.ex"
          )
        end

      assert Exception.message(error) =~ "multiple generators"
      assert Exception.message(error) =~ "nested"
    end

    test "unsupported for options fail compilation" do
      error =
        assert_raise CompileError, fn ->
          Code.compile_string(
            """
            defmodule DslErgonomicsBadForOptionScreen do
              use Dala.Spark.Dsl
              attributes do
                attribute :items, :list, default: []
              end
              screen name: :bad_for_option do
                for item <- @items, into: %{} do
                  text item
                end
              end
            end
            """,
            "dsl_ergonomics_bad_for_option.ex"
          )
        end

      assert Exception.message(error) =~ "unsupported `for` option :into"
      assert Exception.message(error) =~ "Supported options"
    end
  end

  describe "row ids (1.6)" do
    test "row roots keep compatible ids and multiple children get unique ids" do
      items = [%{id: 1, a: "a1", b: "b1"}, %{id: 2, a: "a2", b: "b2"}]
      {tree, _} = render(RowIdsScreen, %{items: items})

      rows =
        tree
        |> all_nodes()
        |> Enum.filter(&(Map.get(&1, :id) == "for:item-1" || Map.get(&1, :id) == "for:item-2"))

      assert length(rows) == 2

      row = Enum.find(all_nodes(tree), &(Map.get(&1, :id) == "for:item-1"))
      assert row.type == :row
      child_ids = Enum.map(row.children, & &1.id)
      assert child_ids == ["for:item-1:c0", "for:item-1:c1"]
      assert Enum.uniq(child_ids) == child_ids
    end
  end

  describe "compute captures and module aliases (1.7)" do
    test "compute captures resolve and native_view aliases render module atoms" do
      {tree, _} = render(CaptureScreen, %{count: 3})
      node_texts = texts(tree)
      assert "n=3" in node_texts
      assert "size=1" in node_texts

      native = Enum.find(all_nodes(tree), &(&1.type == :native_view))
      assert native.props.module == MyApp.Chart
      assert native.props.id == :revenue
    end
  end

  describe "errors and clean compilation (1.8)" do
    test "unknown components and props suggest close matches with lines" do
      component_error =
        assert_raise CompileError, fn ->
          Code.compile_string(
            """
            defmodule DslErgonomicsTypoComponentScreen do
              use Dala.Spark.Dsl
              screen name: :typo_component do
                colum padding: 4 do
                  text "hello"
                end
              end
            end
            """,
            "dsl_ergonomics_typo_component.ex"
          )
        end

      assert Exception.message(component_error) =~ "Unknown component :colum"
      assert Exception.message(component_error) =~ "Did you mean :column?"
      assert component_error.line > 0

      prop_error =
        assert_raise CompileError, fn ->
          Code.compile_string(
            """
            defmodule DslErgonomicsTypoPropScreen do
              use Dala.Spark.Dsl
              screen name: :typo_prop do
                text "hello", weight: "bold"
              end
            end
            """,
            "dsl_ergonomics_typo_prop.ex"
          )
        end

      assert Exception.message(prop_error) =~ "unknown prop :weight on :text"
      assert Exception.message(prop_error) =~ "Did you mean :font_weight?"
      assert prop_error.line > 0
    end

    test "a valid DSL screen compiles without internal warnings" do
      output =
        capture_io(:stderr, fn ->
          Code.compile_string(
            """
            defmodule DslErgonomicsCleanScreen do
              use Dala.Spark.Dsl
              attributes do
                attribute :count, :integer, default: 0
              end
              screen name: :clean do
                text "Count: @count"
              end
              def handle_event(:noop, _params, socket), do: {:noreply, socket}
            end
            """,
            "dsl_ergonomics_clean.ex"
          )
        end)

      refute output =~ "_spark_dsl_opts"
      refute output =~ "warning:"
    end
  end
end

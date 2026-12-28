defmodule Dala.Spark.DslAuthoringTest do
  use ExUnit.Case, async: false

  defmodule SharedComponents do
    use Dala.Spark.Components

    defui shared_badge(label) do
      badge(count: 1) do
        text(label)
      end
    end

    defui shared_button(label) do
      button(label, on_tap: :shared_tap)
    end
  end

  defmodule AttributeInferenceScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:count, default: 0)
      attribute(:name, default: "x")
      attribute(:flag, default: false)
      attribute(:ratio, default: 0.5)
      attribute(:mode, default: :idle)
      attribute(:items, default: [])
      attribute(:meta, default: %{})
      attribute(:token, :string)
    end

    screen name: :attribute_inference do
      text("ok")
    end
  end

  defmodule ComputedScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:price, :integer, default: 10)
      attribute(:qty, :integer, default: 2)
      computed(:subtotal, fn assigns -> assigns[:price] * assigns[:qty] end)
      computed(:total_text, fn assigns -> "Total: #{assigns[:subtotal]}" end)
    end

    screen name: :computed do
      column do
        text("@total_text")

        if @subtotal > 10 do
          text("big")
        end
      end
    end
  end

  defmodule ForwardDefuiScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:items, :list, default: [%{id: 1, label: "A"}, %{id: 2, label: "B"}])
      attribute(:heading, :map, default: %{title: "H", items: ["x", "y"]})
    end

    screen name: :forward_defui do
      column do
        for item <- @items, id: item.id do
          task_row(item)
        end

        heading_rows(@heading)
      end
    end

    defui task_row(task) do
      row do
        text(task.label)
      end
    end

    defui heading_rows(heading) do
      column do
        text(heading.title)

        for item <- heading.items do
          text(item)
        end
      end
    end
  end

  defmodule ImportedComputedScreen do
    use Dala.Spark.Dsl, components: [Dala.Spark.DslAuthoringTest.SharedComponents]

    screen name: :imported_computed do
      column do
        shared_badge("New")
        shared_button("Save")
      end
    end

    def handle_event(:shared_tap, _params, socket), do: {:noreply, socket}
  end

  defmodule MissingHandlerScreens do
    defmodule LocalDefuiHandlerScreen do
      use Dala.Spark.Dsl

      defui fragment do
        button("Go", on_tap: :missing_local)
      end

      screen name: :local_defui_handler do
        column do
          fragment()
        end
      end
    end

    defmodule SharedHandlerScreen do
      use Dala.Spark.Dsl, components: [Dala.Spark.DslAuthoringTest.SharedComponents]

      screen name: :shared_handler do
        column do
          shared_button("Go")
        end
      end
    end

    defmodule DefuiUsedHandlerScreen do
      use Dala.Spark.Dsl

      defui fragment do
        button("Go", on_tap: :used_in_defui)
      end

      screen name: :defui_used_handler do
        column do
          fragment()
        end
      end

      def handle_event(:used_in_defui, _params, socket), do: {:noreply, socket}
    end
  end

  defp render(mod, assigns \\ %{}) do
    {:ok, socket} = mod.mount(%{}, %{}, Dala.Socket.new(mod))
    socket = Dala.Socket.assign(socket, assigns)
    tree = mod.render(socket.assigns) |> Dala.Ui.List.expand(%{}, self(), socket.assigns)
    {tree, socket, mod.render(socket.assigns)}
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

  describe "attribute declarations (2.1)" do
    test "types are inferred from literal defaults" do
      attrs =
        AttributeInferenceScreen.__spark_dsl__().attributes
        |> Map.new(&{&1.name, &1.type})

      assert attrs[:count] == :integer
      assert attrs[:name] == :string
      assert attrs[:flag] == :boolean
      assert attrs[:ratio] == :float
      assert attrs[:mode] == :atom
      assert attrs[:items] == :list
      assert attrs[:meta] == :map
      assert attrs[:token] == :string

      {:ok, socket} =
        AttributeInferenceScreen.mount(%{}, %{}, Dala.Socket.new(AttributeInferenceScreen))

      assert socket.assigns.count == 0
      assert socket.assigns.name == "x"
      assert socket.assigns.token == nil
    end

    test "literal default mismatch fails compilation" do
      error =
        assert_raise CompileError, fn ->
          Code.compile_string(
            """
            defmodule DslAttrMismatchScreen do
              use Dala.Spark.Dsl
              attributes do
                attribute :count, :integer, default: "many"
              end
              screen name: :attr_mismatch do
                text "x"
              end
            end
            """,
            "dsl_attr_mismatch.ex"
          )
        end

      assert Exception.message(error) =~ "does not match type :integer"
    end

    test "invalid explicit type fails compilation" do
      error =
        assert_raise CompileError, fn ->
          Code.compile_string(
            """
            defmodule DslAttrInvalidTypeScreen do
              use Dala.Spark.Dsl
              attributes do
                attribute :count, :decimal
              end
              screen name: :attr_invalid do
                text "x"
              end
            end
            """,
            "dsl_attr_invalid.ex"
          )
        end

      assert Exception.message(error) =~ "invalid type :decimal"
      assert Exception.message(error) =~ "Valid types"
    end

    test "missing type without literal default fails compilation" do
      error =
        assert_raise CompileError, fn ->
          Code.compile_string(
            """
            defmodule DslAttrNoTypeScreen do
              use Dala.Spark.Dsl
              attributes do
                attribute :count
              end
              screen name: :attr_no_type do
                text "x"
              end
            end
            """,
            "dsl_attr_no_type.ex"
          )
        end

      assert Exception.message(error) =~ "requires a type"
    end

    test "duplicate attribute fails compilation" do
      error =
        assert_raise CompileError, fn ->
          Code.compile_string(
            """
            defmodule DslAttrDuplicateScreen do
              use Dala.Spark.Dsl
              attributes do
                attribute :count, :integer, default: 0
                attribute :count, :integer, default: 1
              end
              screen name: :attr_dup do
                text "x"
              end
            end
            """,
            "dsl_attr_duplicate.ex"
          )
        end

      assert Exception.message(error) =~ "duplicate attribute :count"
    end
  end

  describe "single screen section (2.2)" do
    test "duplicate screen blocks fail compilation" do
      error =
        assert_raise CompileError, fn ->
          Code.compile_string(
            """
            defmodule DslDuplicateScreen do
              use Dala.Spark.Dsl
              screen name: :a do
                text "a"
              end
              screen name: :b do
                text "b"
              end
            end
            """,
            "dsl_duplicate_screen.ex"
          )
        end

      assert Exception.message(error) =~ "duplicate `screen` block"
      assert error.line > 0
    end

    test "single screen infers its name from the module" do
      [{mod, _beam}] =
        Code.compile_string(
          """
          defmodule DslAuthoringInference.CounterScreen do
            use Dala.Spark.Dsl
            screen do
              text "hi"
            end
          end
          """,
          "dsl_inferred_screen.ex"
        )

      assert mod.__spark_dsl__().screen_name == :counter
    end
  end

  describe "computed attributes (2.3)" do
    test "computed values resolve in refs, conditions, and update after assign changes" do
      {tree, socket, raw} = render(ComputedScreen)
      assert "Total: 20" in texts(tree)
      assert "big" in texts(tree)
      refute Map.has_key?(socket.assigns, :subtotal)
      assert Map.has_key?(socket.assigns, :price)

      {tree2, _socket2, _raw2} = render(ComputedScreen, %{price: 5})
      assert "Total: 10" in texts(tree2)
      refute "big" in texts(tree2)
      # The computed values are not in raw render assigns; they are render-local.
      assert [%{type: :column, children: [_ | _]}] = raw
    end

    test "computed collision with attribute or another computed fails" do
      error =
        assert_raise CompileError, fn ->
          Code.compile_string(
            """
            defmodule DslComputedCollisionScreen do
              use Dala.Spark.Dsl
              attributes do
                attribute :total, :integer, default: 0
                computed :total, fn assigns -> assigns[:total] || 0 end
              end
              screen name: :computed_collision do
                text "@total"
              end
            end
            """,
            "dsl_computed_collision.ex"
          )
        end

      assert Exception.message(error) =~ "duplicate attribute :total"
    end
  end

  describe "local defui composition (2.4)" do
    test "defui can be called before its definition and params work in body loops" do
      {tree, _, _} = render(ForwardDefuiScreen)
      node_texts = texts(tree)
      assert "A" in node_texts
      assert "B" in node_texts
      assert "H" in node_texts
      assert "x" in node_texts
      assert "y" in node_texts
    end

    test "forward defui wrong arity fails compilation" do
      error =
        assert_raise CompileError, fn ->
          Code.compile_string(
            """
            defmodule DslForwardWrongArityScreen do
              use Dala.Spark.Dsl
              screen name: :forward_wrong_arity do
                column do
                  header()
                end
              end
              defui header(title) do
                text title
              end
            end
            """,
            "dsl_forward_wrong_arity.ex"
          )
        end

      assert Exception.message(error) =~ "header/2 called with 0 argument"
    end
  end

  describe "shared components (2.5)" do
    test "component modules export reusable components to multiple screens" do
      {tree, _, _} = render(ImportedComputedScreen)
      node_texts = texts(tree)
      assert "New" in node_texts
      assert Enum.any?(all_nodes(tree), &(&1.type == :button and &1.props.text == "Save"))

      [{mod2, _beam}] =
        Code.compile_string(
          """
          defmodule DslSecondSharedScreen do
            use Dala.Spark.Dsl, components: [Dala.Spark.DslAuthoringTest.SharedComponents]
            screen name: :second_shared do
              column do
                shared_badge("Other")
              end
            end
          end
          """,
          "dsl_second_shared.ex"
        )

      {tree2, _, _} = render(mod2)
      assert "Other" in texts(tree2)
    end

    test "imported component wrong arity fails compilation" do
      error =
        assert_raise CompileError, fn ->
          Code.compile_string(
            """
            defmodule DslSharedWrongArityScreen do
              use Dala.Spark.Dsl, components: [Dala.Spark.DslAuthoringTest.SharedComponents]
              screen name: :shared_wrong_arity do
                shared_badge()
              end
            end
            """,
            "dsl_shared_wrong_arity.ex"
          )
        end

      assert Exception.message(error) =~ "shared_badge/2 called with 0 argument"
    end

    test "circular component imports fail compilation" do
      error =
        assert_raise CompileError, fn ->
          Code.compile_string(
            """
            defmodule DslComponentSelfCycle do
              use Dala.Spark.Components, components: [DslComponentSelfCycle]
            end
            """,
            "dsl_component_cycle.ex"
          )
        end

      assert Exception.message(error) =~ "circular component imports"
    end
  end

  describe "handler verification for defui components (2.6)" do
    test "missing handlers referenced in local and shared defui bodies warn" do
      local_mod = MissingHandlerScreens.LocalDefuiHandlerScreen
      local_info = local_mod.__spark_dsl__()

      local_warnings =
        Dala.Spark.DslVerifier.verify_from_raw(
          local_mod,
          local_info.entities,
          local_info.attributes,
          []
        )

      assert Enum.any?(local_warnings, fn w ->
               w.type == :warning and w.message =~ ":missing_local"
             end)

      shared_mod = MissingHandlerScreens.SharedHandlerScreen
      shared_info = shared_mod.__spark_dsl__()

      shared_warnings =
        Dala.Spark.DslVerifier.verify_from_raw(
          shared_mod,
          shared_info.entities,
          shared_info.attributes,
          []
        )

      assert Enum.any?(shared_warnings, fn w ->
               w.type == :warning and w.message =~ ":shared_tap"
             end)
    end

    test "handlers used inside defui bodies are not reported unused" do
      mod = MissingHandlerScreens.DefuiUsedHandlerScreen
      info = mod.__spark_dsl__()

      warnings =
        Dala.Spark.DslVerifier.verify_from_raw(
          mod,
          info.entities,
          info.attributes,
          [:used_in_defui]
        )

      refute Enum.any?(warnings, fn w ->
               String.contains?(w.message, ":used_in_defui") and
                 String.contains?(w.message, "never referenced")
             end)
    end
  end
end

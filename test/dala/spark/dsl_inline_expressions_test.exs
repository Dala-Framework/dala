defmodule Dala.Spark.DslInlineExpressionsTest do
  use ExUnit.Case, async: true

  defp find_by_type(nodes, type) when is_list(nodes) do
    Enum.flat_map(nodes, fn node ->
      children = Map.get(node, :children, [])

      if node.type == type do
        [node | find_by_type(children, type)]
      else
        find_by_type(children, type)
      end
    end)
  end

  defmodule RadioExprScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:plan, :string, default: "starter")
    end

    screen name: :radio_expr do
      column do
        radio(
          selected: @plan == "starter",
          on_select: :plan_starter,
          label: "Starter plan",
          group: "plan"
        )

        radio(selected: @plan == "pro", on_select: :plan_pro, label: "Pro plan", group: "plan")
      end
    end
  end

  test "ref-bearing comparison expression in prop evaluates at render time" do
    radios =
      Dala.Spark.DslInlineExpressionsTest.RadioExprScreen.render(%{plan: "starter"})
      |> find_by_type(:radio)

    assert [%{props: %{selected: true}}, %{props: %{selected: false}}] = radios

    radios =
      Dala.Spark.DslInlineExpressionsTest.RadioExprScreen.render(%{plan: "pro"})
      |> find_by_type(:radio)

    assert [%{props: %{selected: false}}, %{props: %{selected: true}}] = radios
  end

  defmodule PropExprScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:flag, :boolean, default: false)
      attribute(:count, :integer, default: 0)
      attribute(:name, :string, default: "bob")
    end

    screen name: :prop_expr do
      column do
        toggle(value: !@flag, on_change: :toggle)
        button("Go", disabled: @count > 0, on_tap: :go)
        text(@name <> "!")
      end
    end
  end

  test "boolean/comparison/string ref expressions in props render" do
    nodes =
      Dala.Spark.DslInlineExpressionsTest.PropExprScreen.render(%{
        flag: false,
        count: 2,
        name: "bob"
      })

    [toggle] = find_by_type(nodes, :toggle)
    assert toggle.props.value == true
    [button] = find_by_type(nodes, :button)
    assert button.props.disabled == true
    [name_text] = find_by_type(nodes, :text)
    assert name_text.props.text == "bob!"

    nodes =
      Dala.Spark.DslInlineExpressionsTest.PropExprScreen.render(%{
        flag: true,
        count: 0,
        name: "ann"
      })

    [toggle] = find_by_type(nodes, :toggle)
    assert toggle.props.value == false
    [button] = find_by_type(nodes, :button)
    assert button.props.disabled == false
    [name_text] = find_by_type(nodes, :text)
    assert name_text.props.text == "ann!"
  end

  defmodule ConditionExprScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:name, :string, default: "")
    end

    screen name: :cond_expr do
      column do
        if String.starts_with?(@name, "A") do
          text("A-name")
        end
      end
    end
  end

  test "ref-bearing function call in condition works" do
    nodes = Dala.Spark.DslInlineExpressionsTest.ConditionExprScreen.render(%{name: "Ann"})
    expanded = Dala.Ui.List.expand(nodes, %{}, self(), %{name: "Ann"})
    assert [%{props: %{text: "A-name"}}] = find_by_type(expanded, :text)

    nodes = Dala.Spark.DslInlineExpressionsTest.ConditionExprScreen.render(%{name: "Bob"})
    expanded = Dala.Ui.List.expand(nodes, %{}, self(), %{name: "Bob"})
    assert [] = find_by_type(expanded, :text)
  end

  test "ref-free unsupported expression in prop fails with guidance" do
    err =
      assert_raise CompileError, fn ->
        defmodule BadPropExpr do
          use Dala.Spark.Dsl

          screen name: :bad_prop_expr do
            column do
              radio(selected: String.upcase("x") == "Y", label: "x", group: "g")
            end
          end
        end
      end

    assert err.description =~ "compute(fn assigns -> ... end)"
  end

  test "ref-free unsupported expression in condition fails with guidance" do
    err =
      assert_raise CompileError, fn ->
        defmodule BadCondExpr do
          use Dala.Spark.Dsl

          screen name: :bad_cond_expr do
            column do
              if String.upcase("x") == "Y" do
                text("nope")
              end
            end
          end
        end
      end

    assert err.description =~ "compute(fn assigns -> ... end)"
  end

  defmodule LoopExprScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:items, :list, default: [])
      attribute(:selected_id, :integer, default: 0)
    end

    screen name: :loop_expr do
      column do
        for item <- @items do
          radio(selected: item.id == @selected_id, label: item.label, group: "items")
        end
      end
    end
  end

  test "prop expression with loop var and @ref evaluates per row" do
    assigns = %{items: [%{id: 1, label: "A"}, %{id: 2, label: "B"}], selected_id: 2}

    nodes =
      Dala.Spark.DslInlineExpressionsTest.LoopExprScreen.render(assigns)
      |> Dala.Ui.List.expand(%{}, self(), assigns)

    radios = find_by_type(nodes, :radio)

    assert [%{props: %{selected: false, label: "A"}}, %{props: %{selected: true, label: "B"}}] =
             radios
  end

  test "undeclared @ref inside prop expression emits warning" do
    warning =
      ExUnit.CaptureIO.capture_io(:standard_error, fn ->
        Code.compile_string("""
        defmodule Dala.Spark.DslInlineExpressionsTest.WarnExprScreen do
          use Dala.Spark.Dsl

          attributes do
            attribute :name, :string, default: ""
          end

          screen name: :warn_expr do
            column do
              button "ok", disabled: @missing == "x", on_tap: :ok
            end
          end
        end
        """)
      end)

    assert warning =~ "@missing"
    assert warning =~ "not a declared attribute"
  end

  defmodule DefuiExprScreen do
    use Dala.Spark.Dsl

    attributes do
      attribute(:selected_id, :integer, default: 0)
    end

    defui pick(label, id) do
      radio(selected: id == @selected_id, label: label, group: "items")
    end

    screen name: :defui_expr do
      column do
        pick("A", 1)
        pick("B", 2)
      end
    end
  end

  test "defui arg + @ref expression in prop renders" do
    nodes = Dala.Spark.DslInlineExpressionsTest.DefuiExprScreen.render(%{selected_id: 2})
    radios = find_by_type(nodes, :radio)

    assert [%{props: %{selected: false, label: "A"}}, %{props: %{selected: true, label: "B"}}] =
             radios
  end
end

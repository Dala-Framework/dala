defmodule Dala.Spark.DslRefactorGuardTest do
  use ExUnit.Case, async: true

  defp drain_mailbox do
    receive do
      _ -> drain_mailbox()
    after
      0 -> :ok
    end
  end

  describe "render expansion (task 1.1 guard)" do
    defmodule GuardRenderScreen do
      use Dala.Spark.Dsl

      defui row_item(label) do
        text(label, text_size: :md)
      end

      attributes do
        attribute(:count, :integer, default: 2)
        attribute(:show, :boolean, default: true)
        attribute(:items, :list, default: [%{id: 1, name: "A"}, %{id: 2, name: "B"}])
      end

      screen name: :guard_render do
        column do
          text("Count: @count")
          text(@count)
          text("big", text_size: compute(fn a -> if a[:count] > 1, do: :xl, else: :sm end))

          if @show do
            text("visible")
          else
            text("hidden")
          end

          for item <- @items, id: item.id do
            row_item(item.name)
          end
        end
      end

      def handle_event(_event, _params, socket), do: {:noreply, socket}
    end

    test "@ref interpolation, bare ref, compute, conditional, keyed for+defui expand" do
      drain_mailbox()
      socket = Dala.Socket.new(GuardRenderScreen)
      {:ok, socket} = GuardRenderScreen.mount(%{}, %{}, socket)
      [column] = GuardRenderScreen.render(socket.assigns)

      [count_text, bare_count, sized, conditional, for_node] = column.children

      assert count_text.props.text == "Count: 2"
      assert bare_count.props.text == 2
      assert sized.props.text_size == :xl
      assert conditional.type == :conditional
      assert [%{props: %{text: "visible"}}] = conditional.then_children
      assert [%{props: %{text: "hidden"}}] = conditional.else_children

      assert for_node.type == :for

      [row1, row2] =
        for_node.props.items_fn.("root", %{id: 1, name: "A"}, socket.assigns) ++
          for_node.props.items_fn.("root", %{id: 2, name: "B"}, socket.assigns)

      # first item produced
      assert row1.props.text == "A"
      assert row1.id == "root:item-1"
      assert row2.props.text == "B"
      assert row2.id == "root:item-2"
    end

    test "unkeyed for uses deterministic fallback ids" do
      defmodule GuardUnkeyed do
        use Dala.Spark.Dsl

        attributes do
          attribute(:items, :list, default: [%{name: "X"}])
        end

        screen name: :guard_unkeyed do
          column do
            for item <- @items do
              text(item.name)
            end
          end
        end

        def handle_event(_event, _params, socket), do: {:noreply, socket}
      end

      socket = Dala.Socket.new(GuardUnkeyed)
      {:ok, socket} = GuardUnkeyed.mount(%{}, %{}, socket)
      [column] = GuardUnkeyed.render(socket.assigns)
      [for_node] = column.children
      [row] = for_node.props.items_fn.("p", %{name: "X"}, socket.assigns)
      assert row.id == "p:item-#{:erlang.phash2(%{name: "X"})}"
      assert row.props.text == "X"
    end
  end

  describe "verifier diagnostics (task 1.2 guard)" do
    alias Dala.Spark.DslVerifier

    test "unknown component is reported" do
      entities = [%{type: :unknown_component, name: :colum, props: %{}, children: [], line: 3}]
      warnings = DslVerifier.verify_from_raw(GuardUnknown, entities, [], [])

      assert Enum.any?(
               warnings,
               &(&1.type == :error and &1.message =~ "Unknown component :colum")
             )
    end

    test "unknown prop and invalid handler/event values are reported" do
      entities = [
        %{
          type: :text,
          props: %{text: "hi", unknown_prop: 1, on_tap: "not_atom"},
          children: [],
          line: 5
        }
      ]

      warnings = DslVerifier.verify_from_raw(GuardProps, entities, [], [])

      assert Enum.any?(
               warnings,
               &(&1.type == :warning and &1.message =~ "Unknown prop :unknown_prop")
             )

      assert Enum.any?(warnings, &(&1.type == :error and &1.message =~ "Event handler :on_tap"))
    end

    test "leaf with children is reported" do
      entities = [
        %{
          type: :text,
          props: %{text: "parent"},
          children: [%{type: :text, props: %{text: "child"}, children: [], line: 2}],
          line: 1
        }
      ]

      warnings = DslVerifier.verify_from_raw(GuardLeaf, entities, [], [])
      assert Enum.any?(warnings, &(&1.type == :error and &1.message =~ "Leaf component :text"))
    end

    test "invalid variant and invalid attribute type are reported" do
      entities = [%{type: :text, props: %{text: "x", variant: :nope}, children: [], line: 7}]
      attrs = [%{name: :bad, type: :wat, line: 2}]

      warnings = DslVerifier.verify_from_raw(GuardVariant, entities, attrs, [])

      assert Enum.any?(warnings, &(&1.type == :warning and &1.message =~ "Invalid variant :nope"))
      assert Enum.any?(warnings, &(&1.type == :error and &1.message =~ "invalid type :wat"))
    end
  end
end

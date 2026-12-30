defmodule Dala.SparkMarkersVerifierCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.Spark.DslVerifier
  alias Dala.Spark.Transformers.Render.Markers

  test "render markers resolve refs, tag rows, and substitute all value shapes" do
    assigns = %{title: "T", user: %{name: "Alice", meta: %{age: 30}}}
    item = %{name: "Bob", meta: %{age: 40}}

    assert Markers.resolve_loop_refs(:other, item, "row") == :other

    node = %{
      id: "old",
      props: %{
        a: {:loop_ref, :item, [:meta, :age]},
        b: {:loop_ref, :item, :name},
        c: {:loop_ref, :item},
        d: {:loop_ref, :item, [1]},
        e: {:x, {:loop_ref, :item, :name}},
        f: {:{}, [], [1, {:loop_ref, :item, :name}]},
        g: [1, 2],
        h: %{k: 1}
      },
      children: [%{id: "child", props: %{}, children: []}]
    }

    resolved = Markers.resolve_loop_refs(node, item, "row")
    assert resolved.id == "row"
    assert resolved.props.a == 40
    assert resolved.props.b == "Bob"
    assert resolved.props.c == item
    assert hd(hd(resolved.children).id |> String.split(":c")) == "row"

    tagged =
      Markers.tag_row(
        [
          %{
            id: nil,
            props: %{},
            children: [%{type: :text}],
            then_children: [%{type: :a}],
            else_children: [%{type: :b}]
          },
          %{type: :text}
        ],
        "row_1"
      )

    assert Enum.at(tagged, 0).id == "row_1"
    assert Enum.at(tagged, 0).children |> hd() |> Map.get(:id) == "row_1:c0"
    assert Enum.at(tagged, 0).then_children |> hd() |> Map.get(:id) == "row_1:t0"
    assert Enum.at(tagged, 0).else_children |> hd() |> Map.get(:id) == "row_1:e0"
    assert Enum.at(tagged, 1).id == "row_1:c1"
    assert Markers.tag_row(%{id: nil}, "single").id == "single"
    assert Markers.tag_row(:other, "single") == :other
    assert Markers.tag_node(%{id: nil} |> Map.put(:children, :bad), "id").id == "id"
    assert Markers.tag_node(%{__struct__: Date, id: nil}, "id") |> is_struct(Date)

    assert Markers.key_string(nil) == "nil"
    assert Markers.key_string(:abc) == "abc"
    assert Markers.key_string(123) == "123"
    assert Markers.key_string([1, 2]) == "[1, 2]"

    assert Markers.substitute_markers({:dala_ref, [:title]}, item, assigns) == "T"
    assert Markers.substitute_markers({:dala_ref, :title}, item, assigns) == "T"
    assert Markers.substitute_markers({:loop_ref, :item, [:meta, :age]}, item, assigns) == 40
    assert Markers.substitute_markers({:loop_ref, :item, :name}, item, assigns) == "Bob"
    assert Markers.substitute_markers({:loop_ref, :item}, item, assigns) == item

    assert Markers.substitute_markers({:a, {:loop_ref, :item, :name}}, item, assigns) ==
             {:a, "Bob"}

    assert Markers.substitute_markers({:{}, [], [1, {:loop_ref, :item, :name}]}, item, assigns) ==
             {:{}, [], [1, "Bob"]}

    assert Markers.substitute_markers([1, {:loop_ref, :item, :name}], item, assigns) == [1, "Bob"]

    assert Markers.substitute_markers(%{k: {:loop_ref, :item, :name}}, item, assigns) == %{
             k: "Bob"
           }

    assert Markers.substitute_markers("plain", item, assigns) == "plain"
  end

  test "dsl verifier module/defined handlers, raw verification, closest match, and report/print" do
    assert DslVerifier.event_handler_props() |> is_list()
    assert DslVerifier.valid_attribute_types() |> is_list()

    non_atom = DslVerifier.verify_module(123)
    assert List.first(non_atom).type == :error
    assert List.first(non_atom).message =~ "not loaded"

    missing = DslVerifier.verify_module(NoSuchScreenModuleXYZ)
    assert List.first(missing).type == :warning
    assert List.first(missing).message =~ "does not appear to be a Dala screen"

    # Compile a beam file with varied handle_event patterns and inspect defined handlers
    tmp = Path.join(System.tmp_dir!(), "dsl_verifier_beam_#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    mod_name = "Dala.SparkVerifierBeam#{System.unique_integer([:positive])}"
    source = Path.join(tmp, "screen.ex")

    File.write!(source, """
    defmodule #{mod_name} do
      def __spark_dsl__ do
        %{entities: [
          %{type: :text, props: %{variant: 123, text: "x"}, children: [], line: 2},
          %{type: :column, props: %{unknown_prop: 1}, children: [
            %{type: :text, props: %{variant: :not_a_real_variant}, children: [], line: 3},
            %{type: :cell, props: %{on_tap: "bad"}, children: [], line: 4}
          ], line: 1}
        ], attributes: [
          %{name: :flag, type: nil, line: 1},
          %{name: :bad, type: :not_a_type, line: 2},
          %{name: :computed, fun: fn x -> x end}
        ]}
      end

      def handle_event(:save, _params, socket), do: {:noreply, socket}
      def handle_event({:change, :volume, v}, _params, socket), do: {:noreply, socket}
      def handle_event({:tap, {:list, id, :select, index}}, _params, socket), do: {:noreply, socket}
      def handle_event({:select, id}, _params, socket), do: {:noreply, socket}
      def handle_event({:action, :foo}, _params, socket), do: {:noreply, socket}
      def handle_event({:back}, _params, socket), do: {:noreply, socket}
      def handle_event({:other, :name}, _params, socket), do: {:noreply, socket}
      def handle_event(_other, _params, socket), do: {:noreply, socket}
    end
    """)

    mod = String.to_atom("Elixir.#{mod_name}")

    try do
      {output, exit_code} = System.cmd("elixirc", ["-o", tmp, source], stderr_to_stdout: true)
      assert exit_code == 0, output
      Code.prepend_path(tmp)
      assert {:module, ^mod} = Code.ensure_loaded(mod)
      handlers = DslVerifier.defined_handlers(mod)
      assert is_list(handlers)
      assert :save in handlers

      warnings = DslVerifier.handler_warnings(mod)
      assert is_list(warnings)
      report = DslVerifier.format_report(warnings)
      assert is_binary(report)
    after
      _ = :code.purge(mod)
      _ = :code.delete(mod)
      _ = Code.delete_path(tmp)
      File.rm_rf!(tmp)
    end

    assert DslVerifier.verify_module(Dala.SparkMarkersVerifierCoverageTest)
           |> hd()
           |> Map.get(:type) == :warning

    raw_warnings =
      DslVerifier.verify_from_raw(
        Dala.SparkMarkersVerifierCoverageTest,
        [
          %{type: :unknown_component, name: :nope, line: 5},
          %{
            type: :text,
            props: %{"bad" => 1, on_tap: "not_atom", variant: :bogus},
            children: [],
            line: 4
          },
          %{
            type: :column,
            props: %{},
            children: [%{type: :text, props: %{}, children: [], line: 6}],
            line: 5
          },
          %{
            type: :conditional,
            props: %{},
            children: [],
            then_children: [%{type: :text, props: %{}, children: [], line: 7}],
            else_children: [],
            line: 3
          },
          %{type: :component, props: %{}, children: [], line: 2},
          %{}
        ],
        [
          %{name: :missing_type, line: 1},
          %{name: :bad_type, type: :bogus, line: 2},
          %{name: :computed, fun: fn x -> x end}
        ],
        :not_available
      )

    assert Enum.any?(raw_warnings, &(&1.type == :error))
    assert Enum.any?(raw_warnings, &(&1.type == :warning))

    assert DslVerifier.verify_from_raw(:mod, [], [], []) == []
    assert DslVerifier.closest_match(:paddin, [:padding, :gap]) == :padding
    assert DslVerifier.closest_match(:zzzz, [:padding]) == nil

    old_shell = Mix.shell()
    Mix.shell(Mix.Shell.Process)

    try do
      assert :ok ==
               DslVerifier.print_warnings([
                 %{type: :error, module: M, line: 2, message: "e"},
                 %{type: :warning, module: M, line: 0, message: "w"},
                 %{type: :info, module: M, line: 0, message: "i"}
               ])

      assert_received {:mix_shell, :info, [msg]}
      assert msg =~ "M"
      assert_received {:mix_shell, :error, [_]}
    after
      Mix.shell(old_shell)
    end
  end
end

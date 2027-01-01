defmodule Dala.Spark.DslVerifierInternalsTest do
  @moduledoc """
  Covers verifier pieces the DSL tests only touch indirectly:
  beam-based handler extraction, report formatting, attribute validation
  and the fuzzy prop-name matcher.
  """

  use ExUnit.Case, async: false

  # Real beam on disk (compiled via elixirc_paths :test) so the beam_lib
  # debug-info path in defined_handlers/1 is exercised.
  @fixture Dala.TestSupport.VerifierFixtureScreen

  describe "defined_handlers/1" do
    test "extracts handle_event clause heads from compiled debug info" do
      handlers = Dala.Spark.DslVerifier.defined_handlers(@fixture)
      assert :increment in handlers
      assert :dead_handler in handlers
      refute :nonexistent in handlers
    end

    test "returns [] for modules without a beam on disk" do
      assert Dala.Spark.DslVerifier.defined_handlers(:definitely_not_compiled) == []
    end

    test "unused handler is flagged via verify_module (inverse check)" do
      warnings = Dala.Spark.DslVerifier.verify_module(@fixture)

      assert %{type: :info, message: message} =
               Enum.find(warnings, &String.contains?(&1.message, "dead_handler"))

      assert String.contains?(message, "never referenced")
    end

    test "missing handler is reported as a warning" do
      warnings = Dala.Spark.DslVerifier.verify_module(@fixture)

      assert %{type: :warning, message: _} =
               Enum.find(warnings, &String.contains?(&1.message, ":reset_missing"))
    end

    test "referenced-and-defined handlers produce no diagnostics" do
      warnings = Dala.Spark.DslVerifier.verify_module(@fixture)
      refute Enum.any?(warnings, &String.contains?(&1.message, ":increment"))
    end
  end

  describe "handler_warnings/1 (after_verify entry point)" do
    test "reports missing and unused handlers for a compiled fixture" do
      warnings = Dala.Spark.DslVerifier.handler_warnings(@fixture)

      assert Enum.any?(
               warnings,
               &(&1.type == :warning and String.contains?(&1.message, ":reset_missing"))
             )

      assert Enum.any?(
               warnings,
               &(&1.type == :info and String.contains?(&1.message, ":dead_handler"))
             )
    end

    test "returns [] for modules without a beam or __spark_dsl__" do
      assert Dala.Spark.DslVerifier.handler_warnings(:no_such_screen) == []
    end
  end

  describe "attribute verification" do
    test "unsupported attribute types are reported" do
      warnings =
        Dala.Spark.DslVerifier.verify_from_raw(
          SomeModule,
          [],
          [%{name: :bad, type: :nonsense_type, default: nil}],
          []
        )

      assert Enum.any?(warnings, &(&1.type == :error and String.contains?(&1.message, "bad")))
    end

    test "supported attribute types pass silently" do
      warnings =
        Dala.Spark.DslVerifier.verify_from_raw(
          SomeModule,
          [],
          [%{name: :ok, type: :integer, default: 0}],
          []
        )

      assert warnings == []
    end
  end

  describe "diagnostic envelope (build diagnostics)" do
    test "nested component diagnostics include component path and hint" do
      warnings =
        Dala.Spark.DslVerifier.verify_from_raw(
          SomeModule,
          [
            %{
              type: :column,
              props: %{},
              children: [
                %{
                  type: :row,
                  props: %{},
                  children: [
                    %{type: :text, props: %{wight: "bold", text: "x"}, children: [], line: 7}
                  ],
                  line: 2
                }
              ],
              line: 1
            }
          ],
          [],
          []
        )

      assert [w] = Enum.filter(warnings, &String.contains?(&1.message, "Unknown prop"))
      assert w.type == :warning
      assert w.line == 7
      assert w.path =~ "screen > column > row > text"
      assert w.hint =~ "font_weight"
    end

    test "unknown component diagnostic includes path and suggestion hint" do
      warnings =
        Dala.Spark.DslVerifier.verify_from_raw(
          SomeModule,
          [
            %{
              type: :column,
              props: %{},
              children: [%{type: :unknown_component, name: :colum, line: 4}],
              line: 1
            }
          ],
          [],
          []
        )

      assert [w] =
               Enum.filter(
                 warnings,
                 &(&1.type == :error and String.contains?(&1.message, "Unknown component"))
               )

      assert w.path =~ "screen > column > unknown_component"
      assert w.hint =~ "Did you mean :column"
      assert w.message =~ "screen > column > unknown_component"
    end

    test "leaf component with children diagnostic includes path and fix hint" do
      warnings =
        Dala.Spark.DslVerifier.verify_from_raw(
          SomeModule,
          [
            %{
              type: :column,
              props: %{},
              children: [
                %{
                  type: :text,
                  props: %{text: "parent"},
                  children: [%{type: :text, props: %{text: "child"}, children: [], line: 8}],
                  line: 6
                }
              ],
              line: 1
            }
          ],
          [],
          []
        )

      assert [w] =
               Enum.filter(warnings, &String.contains?(&1.message, "does not accept children"))

      assert w.type == :error
      assert w.path == "screen > column > text"
      assert w.hint =~ "container component"
      assert w.line == 6
    end

    test "invalid event handler diagnostic includes path and fix hint" do
      warnings =
        Dala.Spark.DslVerifier.verify_from_raw(
          SomeModule,
          [
            %{
              type: :column,
              props: %{},
              children: [
                %{type: :button, props: %{text: "Go", on_tap: "oops"}, children: [], line: 12}
              ],
              line: 1
            }
          ],
          [],
          []
        )

      assert [w] = Enum.filter(warnings, &String.contains?(&1.message, "Event handler"))
      assert w.type == :error
      assert w.path == "screen > column > button"
      assert w.hint =~ "atom handler name"
      assert w.message =~ "screen > column > button"
    end

    test "missing handler diagnostic includes fix hint and reference path" do
      warnings =
        Dala.Spark.DslVerifier.verify_from_raw(
          SomeModule,
          [
            %{
              type: :button,
              props: %{text: "Save", on_tap: :save_missing},
              children: [],
              line: 9
            }
          ],
          [],
          []
        )

      assert [w] = Enum.filter(warnings, &String.contains?(&1.message, "save_missing"))
      assert w.type == :warning
      assert w.hint =~ "def handle_event(:save_missing"
      assert w.path =~ "screen > button"
      formatted = Dala.Spark.DslVerifier.format_diagnostic(w)
      assert formatted =~ "path: screen > button"
      assert formatted =~ "hint:"
    end

    test "missing handler diagnostic includes multiple reference paths" do
      warnings =
        Dala.Spark.DslVerifier.verify_from_raw(
          SomeModule,
          [
            %{type: :button, props: %{text: "A", on_tap: :save_missing}, children: [], line: 2},
            %{
              type: :row,
              props: %{},
              children: [
                %{
                  type: :button,
                  props: %{text: "B", on_tap: :save_missing},
                  children: [],
                  line: 5
                }
              ],
              line: 3
            }
          ],
          [],
          []
        )

      missing = Enum.filter(warnings, &String.contains?(&1.message, "save_missing"))
      assert missing != []
      assert Enum.any?(missing, &(&1.message =~ "Referenced at:"))
      assert Enum.any?(missing, &(&1.message =~ "screen > button"))
      assert Enum.any?(missing, &(&1.message =~ "screen > row > button"))
    end

    test "invalid attribute type diagnostic includes path and hint" do
      warnings =
        Dala.Spark.DslVerifier.verify_from_raw(
          SomeModule,
          [],
          [%{name: :count, type: :decimal, default: nil, line: 4}],
          []
        )

      assert [w] = Enum.filter(warnings, &String.contains?(&1.message, "invalid type"))
      assert w.type == :error
      assert w.path =~ "attribute :count"
      assert w.hint =~ ":integer"
      assert w.line == 4
    end

    test "format_diagnostic handles missing optional fields" do
      formatted =
        Dala.Spark.DslVerifier.format_diagnostic(%{
          type: :warning,
          module: SomeModule,
          line: 0,
          message: "Something happened"
        })

      assert formatted =~ "WARNING"
      assert formatted =~ "SomeModule"
      assert formatted =~ "location unknown"
      assert formatted =~ "Something happened"
      refute formatted =~ "path:"
      refute formatted =~ "hint:"
    end

    test "format_report includes locations and hints" do
      report =
        Dala.Spark.DslVerifier.format_report([
          %{
            type: :error,
            module: SomeModule,
            line: 3,
            file: "lib/my_screen.ex",
            path: "screen > column > text",
            hint: "Did you mean :font_weight?",
            message: "Unknown prop :wight on :text."
          }
        ])

      assert report =~ "lib/my_screen.ex:3"
      assert report =~ "screen > column > text"
      assert report =~ "Did you mean :font_weight?"
      assert report =~ "ERROR"
    end

    test "format_report for empty warnings is clean" do
      report = Dala.Spark.DslVerifier.format_report([])
      assert report =~ "No issues found"
    end
  end

  describe "fuzzy prop-name suggestions (via verify_from_raw)" do
    defp verify_prop(key) do
      Dala.Spark.DslVerifier.verify_from_raw(
        SomeModule,
        [%{type: :column, props: %{key => :value}, children: [], line: 1}],
        [],
        []
      )
    end

    test "close typos get a Did-you-mean suggestion" do
      warnings = verify_prop(:gaap)

      assert %{message: msg} =
               Enum.find(warnings, &String.contains?(&1.message, "Unknown prop :gaap"))

      assert String.contains?(msg, "Did you mean")
    end

    test "unrelated prop names get no suggestion" do
      warnings = verify_prop(:zzzzzzzz)

      assert %{message: msg} =
               Enum.find(warnings, &String.contains?(&1.message, "Unknown prop :zzzzzzzz"))

      refute String.contains?(msg, "Did you mean")
    end

    test "non-atom prop keys are reported" do
      warnings =
        Dala.Spark.DslVerifier.verify_from_raw(
          SomeModule,
          [%{type: :column, props: %{"string_key" => 1}, children: [], line: 2}],
          [],
          []
        )

      assert Enum.any?(warnings, &String.contains?(&1.message, "should be an atom"))
    end
  end

  describe "print_warnings/1" do
    test "prints each warning with a type prefix via the Mix shell" do
      warnings = [
        %{type: :warning, module: Foo, line: 3, message: "watch out"},
        %{type: :info, module: Foo, line: 0, message: "fyi"}
      ]

      shell = Mix.shell()
      Mix.shell(Mix.Shell.Process)

      try do
        Dala.Spark.DslVerifier.print_warnings(warnings)
      after
        Mix.shell(shell)
      end

      assert_received {:mix_shell, :info, [warn_line]}
      assert warn_line =~ "⚠"
      assert warn_line =~ "line 3"

      assert_received {:mix_shell, :info, [info_line]}
      assert info_line =~ "ℹ"
      refute info_line =~ "line"
    end
  end
end

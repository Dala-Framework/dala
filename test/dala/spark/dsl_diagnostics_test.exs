defmodule Dala.Spark.DslDiagnosticsTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  test "compile-time DSL error is labeled as error with path and hint" do
    source = """
    defmodule Dala.Spark.DiagnosticsBad#{System.unique_integer([:positive])} do
      use Dala.Spark.Dsl

      screen name: :bad do
        column do
          button "Save", on_tap: "not_an_atom"
        end
      end

      def handle_event(_e, _p, socket), do: {:noreply, socket}
    end
    """

    tmp =
      Path.join(System.tmp_dir!(), "dala_dsl_diag_#{System.unique_integer([:positive])}.ex")

    File.write!(tmp, source)

    try do
      stderr =
        capture_io(:stderr, fn ->
          assert_raise CompileError, fn -> Code.compile_file(tmp) end
        end)

      assert stderr =~ "error: [Dala DSL]"
      refute stderr =~ "warning: [Dala DSL] Event handler"
      assert stderr =~ "path: screen > column > button"
      assert stderr =~ "hint:"
    after
      File.rm(tmp)
    end
  end

  test "verifier warning diagnostics render as warning severity" do
    [w] =
      Dala.Spark.DslVerifier.verify_from_raw(
        SomeScreen,
        [%{type: :text, props: %{wight: "bold", text: "x"}, children: [], line: 3}],
        [],
        []
      )

    assert w.type == :warning
    formatted = Dala.Spark.DslVerifier.format_diagnostic(w)
    assert formatted =~ "WARNING"
    refute formatted =~ "ERROR |"
    assert formatted =~ "screen > text"
  end

  test "parse-time duplicate screen error includes actionable hint" do
    source = """
    defmodule Dala.Spark.DiagnosticsDup#{System.unique_integer([:positive])} do
      use Dala.Spark.Dsl

      screen name: :one do
        text "one"
      end

      screen name: :two do
        text "two"
      end
    end
    """

    tmp =
      Path.join(System.tmp_dir!(), "dala_dsl_diag_#{System.unique_integer([:positive])}.ex")

    File.write!(tmp, source)

    try do
      err = assert_raise CompileError, fn -> Code.compile_file(tmp) end
      msg = Exception.message(err)
      assert msg =~ "duplicate `screen` block"
      assert msg =~ "Hint:"
      assert msg =~ "only one `screen do ... end` block"
    after
      File.rm(tmp)
    end
  end

  test "parse-time unknown prop error keeps suggestion and includes module context" do
    source = """
    defmodule Dala.Spark.DiagnosticsUnknownProp#{System.unique_integer([:positive])} do
      use Dala.Spark.Dsl

      screen name: :bad do
        column do
          text "x", wight: "bold"
        end
      end
    end
    """

    tmp =
      Path.join(System.tmp_dir!(), "dala_dsl_diag_#{System.unique_integer([:positive])}.ex")

    File.write!(tmp, source)

    try do
      err = assert_raise CompileError, fn -> Code.compile_file(tmp) end
      msg = Exception.message(err)
      assert msg =~ "unknown prop :wight"
      assert msg =~ "font_weight"
      assert msg =~ "Dala.Spark.DiagnosticsUnknownProp"
    after
      File.rm(tmp)
    end
  end

  test "parse-time leaf children error includes hint" do
    source = """
    defmodule Dala.Spark.DiagnosticsLeaf#{System.unique_integer([:positive])} do
      use Dala.Spark.Dsl

      screen name: :bad do
        text "x" do
          text "nested"
        end
      end
    end
    """

    tmp =
      Path.join(System.tmp_dir!(), "dala_dsl_diag_#{System.unique_integer([:positive])}.ex")

    File.write!(tmp, source)

    try do
      err = assert_raise CompileError, fn -> Code.compile_file(tmp) end
      msg = Exception.message(err)
      assert msg =~ "does not accept children"
      assert msg =~ "Hint:"
    after
      File.rm(tmp)
    end
  end

  test "format_diagnostic includes file line when present" do
    formatted =
      Dala.Spark.DslVerifier.format_diagnostic(%{
        type: :error,
        module: MyApp.HomeScreen,
        screen: :home,
        file: "lib/my_app/home_screen.ex",
        line: 42,
        path: "screen > column > text",
        hint: "Fix it",
        message: "Bad thing"
      })

    assert formatted =~ "ERROR"
    assert formatted =~ "MyApp.HomeScreen"
    assert formatted =~ "screen :home"
    assert formatted =~ "lib/my_app/home_screen.ex:42"
    assert formatted =~ "path: screen > column > text"
    assert formatted =~ "hint: Fix it"
  end
end

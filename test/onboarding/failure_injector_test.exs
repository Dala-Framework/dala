defmodule Dala.Onboarding.FailureInjectorTest do
  use ExUnit.Case, async: false

  alias Dala.Onboarding.{FailureInjector, Workspace}

  test "filesystem injectors mutate temp project" do
    ws = Workspace.create("inj_#{System.unique_integer([:positive])}")
    ws = Workspace.set_project(ws, "my_app")
    File.mkdir_p!(Path.join([ws.project_dir, "lib", "my_app"]))

    File.write!(
      Path.join([ws.project_dir, "lib/my_app/home_screen.ex"]),
      "def mount(_params, _session, socket) do\nend\n"
    )

    File.mkdir_p!(Path.join([ws.project_dir, "_build/dev/lib/my_app/ebin"]))
    beam = Path.join([ws.project_dir, "_build/dev/lib/my_app/ebin", "Elixir.MyApp.beam"])
    File.write!(beam, "ok")

    assert {:ok, cleanup} = FailureInjector.corrupt_beam(beam)
    assert is_function(cleanup, 0)

    assert {:ok, _undo} = FailureInjector.inject_mount_hang(ws)

    assert File.read!(Path.join([ws.project_dir, "lib/my_app/home_screen.ex"])) =~
             "Process.sleep(:infinity)"

    File.write!(Path.join([ws.project_dir, "lib/my_app/home_screen.ex"]), "defmodule X do end")
    assert {:ok, _undo} = FailureInjector.inject_compile_error(ws, :home_screen)
    assert File.read!(Path.join([ws.project_dir, "lib/my_app/home_screen.ex"])) =~ "syntax error"

    File.mkdir_p!(Path.join(ws.project_dir, "lib"))
    File.mkdir_p!(Path.join([ws.project_dir, "lib", "my_app"]))
    app_file = Path.join([ws.project_dir, "lib/my_app/app.ex"])
    File.write!(app_file, "Dala.Dist.ensure_started(ctx)\n")
    assert {:ok, _undo} = FailureInjector.remove_dist_start(ws)
    refute File.read!(app_file) =~ "ensure_started"

    Workspace.destroy(ws)
  end
end

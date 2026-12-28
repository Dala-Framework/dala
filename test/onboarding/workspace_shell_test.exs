defmodule Dala.Onboarding.WorkspaceShellTest do
  use ExUnit.Case, async: false

  alias Dala.Onboarding.Shell
  alias Dala.Onboarding.Workspace

  test "workspace create/set/destroy and opts" do
    ws = Workspace.create("ws_#{System.unique_integer([:positive])}")
    assert File.dir?(ws.root)
    assert File.dir?(ws.mix_home)
    ws = Workspace.set_project(ws, "my_app")
    assert String.ends_with?(ws.project_dir, "/my_app")
    opts = Workspace.shell_opts(ws)
    assert opts[:cd] == ws.root
    assert opts[:env]["MIX_HOME"] == ws.mix_home
    project_opts = Workspace.project_opts(ws, env: %{"X" => "1"})
    assert project_opts[:cd] == ws.project_dir
    assert project_opts[:env]["X"] == "1"
    assert :ok == Workspace.destroy(ws)
    refute File.exists?(ws.root)
  end

  test "workspace preserve prints and project_opts requires project" do
    ws = Workspace.create("ws_#{System.unique_integer([:positive])}")
    assert_raise RuntimeError, ~r/project_dir not set/, fn -> Workspace.project_opts(ws, []) end
    assert :ok == Workspace.preserve(ws, :boom)
    Workspace.destroy(ws)
  end

  test "shell run success/failure/contains" do
    ws = Workspace.create("ws_#{System.unique_integer([:positive])}")
    ok = Shell.run("echo hello", Workspace.shell_opts(ws))
    assert Shell.success?(ok)
    assert ok.exit_code == 0
    assert Shell.output_contains?(ok, "hello")
    assert Shell.output_contains?(ok, ~r/hell/)
    assert Shell.assert_success!(ok) == ok

    bad = Shell.run("echo nope && exit 7", Workspace.shell_opts(ws))
    refute Shell.success?(bad)
    assert_raise RuntimeError, ~r/exited 7/, fn -> Shell.assert_success!(bad) end

    timed = Shell.run("sleep 1", Workspace.shell_opts(ws, timeout: 10))
    assert timed.timed_out
    assert_raise RuntimeError, ~r/timed out/, fn -> Shell.assert_success!(timed) end
    Workspace.destroy(ws)
  end
end

defmodule Dala.OnboardingSupportTest do
  use ExUnit.Case, async: false

  alias Dala.Onboarding.{DeviceManager, FailureInjector, Shell, Workspace}

  test "workspace create/set_project/env/log/destroy" do
    id = "ws_#{System.unique_integer([:positive])}"
    ws = Workspace.create(id)
    assert File.dir?(ws.root)
    assert File.dir?(ws.mix_home)
    assert File.dir?(ws.hex_home)
    assert File.dir?(ws.logs_dir)

    ws = Workspace.set_project(ws, "my_app")
    assert ws.project_dir == Path.join(ws.root, "my_app")

    opts = Workspace.shell_opts(ws)
    assert opts[:cd] == ws.root
    assert opts[:env]["MIX_HOME"] == ws.mix_home

    project_opts = Workspace.project_opts(ws, env: %{"FOO" => "bar"})
    assert project_opts[:cd] == ws.project_dir
    assert project_opts[:env]["FOO"] == "bar"
    assert project_opts[:env]["HEX_HOME"] == ws.hex_home

    result = %Shell{
      command: "echo hi",
      exit_code: 0,
      output: "hi\n",
      duration_ms: 1,
      timed_out: false
    }

    assert Workspace.log_step(ws, "step1", result) == result
    assert File.exists?(Path.join(ws.logs_dir, "step1.log"))

    assert :ok == Workspace.preserve(ws, :test_reason)
    assert :ok == Workspace.destroy(ws)
    refute File.exists?(ws.root)
  end

  test "workspace project_opts requires project dir" do
    ws = %Workspace{project_dir: nil}

    assert_raise RuntimeError, ~r/project_dir not set/, fn ->
      Workspace.project_opts(ws, [])
    end
  end

  test "shell run success/failure/timeout/output_contains" do
    ok = Shell.run("echo hello", timeout: 5_000)
    assert Shell.success?(ok)
    assert ok.exit_code == 0
    assert Shell.output_contains?(ok, "hello")
    assert Shell.output_contains?(ok, ~r/hell/)
    assert Shell.assert_success!(ok) == ok

    bad = Shell.run("echo nope 1>&2; exit 7", timeout: 5_000)
    refute Shell.success?(bad)
    assert bad.exit_code == 7
    assert_raise RuntimeError, ~r/exited 7/, fn -> Shell.assert_success!(bad) end

    timed = Shell.run("sleep 2", timeout: 10)
    assert timed.timed_out
    assert timed.exit_code == :timeout
    assert_raise RuntimeError, ~r/timed out/, fn -> Shell.assert_success!(timed) end
  end

  test "device manager pure helpers" do
    assert DeviceManager.ios_node_name("demo") == :"demo_ios@127.0.0.1"
    assert DeviceManager.android_node_name("demo") == :"demo_android@127.0.0.1"
  end

  test "failure injector filesystem operations on temp workspace" do
    ws = Workspace.create("inj_#{System.unique_integer([:positive])}")
    ws = Workspace.set_project(ws, "my_app")
    File.mkdir_p!(Path.join([ws.project_dir, "lib", "my_app"]))
    File.write!(Path.join([ws.project_dir, "lib/my_app/home_screen.ex"]), "defmodule X do\nend\n")
    File.mkdir_p!(Path.join([ws.project_dir, "_build/dev/lib/my_app/ebin"]))
    beam = Path.join([ws.project_dir, "_build/dev/lib/my_app/ebin", "Elixir.MyApp.beam"])
    File.write!(beam, "ok")

    res = FailureInjector.corrupt_beam(beam)
    assert match?({:ok, _}, res) or res == :ok

    # mount_hang/compile_error/remove_dist_start may return :ok or {:ok, cleanup}
    _ = FailureInjector.inject_mount_hang(ws)
    _ = FailureInjector.inject_compile_error(ws, :home_screen)
    content = File.read!(Path.join([ws.project_dir, "lib/my_app/home_screen.ex"]))
    assert content != ""

    File.mkdir_p!(Path.join(ws.project_dir, "lib"))
    File.mkdir_p!(Path.join([ws.project_dir, "lib", "my_app"]))
    File.write!(Path.join(ws.project_dir, "lib/dala.ex"), "Dala.Dist.start_link()")
    File.write!(Path.join([ws.project_dir, "lib/my_app/app.ex"]), "Dala.Dist.start_link()")

    try do
      _ = FailureInjector.remove_dist_start(ws)
    rescue
      _ -> :ok
    end

    Workspace.destroy(ws)
  end
end

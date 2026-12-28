defmodule Dala.OnboardingExtraCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.Onboarding.{Case, DeviceManager, FailureInjector, Shell, Workspace}

  defp write_exec(path, content) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, content)
    File.chmod!(path, 0o755)
  end

  defp shell_result(exit_code, output, command \\ "cmd") do
    %Shell{
      command: command,
      exit_code: exit_code,
      output: output,
      duration_ms: 1,
      timed_out: false
    }
  end

  setup do
    old_env = %{
      "PATH" => System.get_env("PATH"),
      "ANDROID_HOME" => System.get_env("ANDROID_HOME"),
      "FAKE_XCRUN_NO_RUNTIME" => System.get_env("FAKE_XCRUN_NO_RUNTIME"),
      "FAKE_XCRUN_FAIL" => System.get_env("FAKE_XCRUN_FAIL"),
      "FAKE_XCRUN_BAD_CREATE" => System.get_env("FAKE_XCRUN_BAD_CREATE"),
      "FAKE_AVDMANAGER_FAIL" => System.get_env("FAKE_AVDMANAGER_FAIL"),
      "FAKE_SDKMANAGER_FAIL" => System.get_env("FAKE_SDKMANAGER_FAIL")
    }

    tmp =
      Path.join(System.tmp_dir!(), "dala_onboarding_extra_#{System.unique_integer([:positive])}")

    File.mkdir_p!(tmp)
    bin = Path.join(tmp, "bin")

    write_exec(Path.join(bin, "xcrun"), """
    #!/bin/sh
    if [ "$1" = "simctl" ] && [ "$2" = "list" ] && [ "$3" = "runtimes" ]; then
      if [ -n "$FAKE_XCRUN_FAIL" ]; then exit 1; fi
      if [ -n "$FAKE_XCRUN_NO_RUNTIME" ]; then echo ""; exit 0; fi
      echo "com.apple.CoreSimulator.SimRuntime.iOS-16-0"
      exit 0
    fi
    if [ "$1" = "simctl" ] && [ "$2" = "create" ]; then
      if [ -n "$FAKE_XCRUN_BAD_CREATE" ]; then echo "bad"; exit 0; fi
      echo "12345678-1234-1234-1234-123456789012"
      exit 0
    fi
    if [ "$1" = "simctl" ] && [ "$2" = "list" ] && [ "$3" = "devices" ]; then
      echo "iPhone (12345678-1234-1234-1234-123456789012) (Booted)"
      exit 0
    fi
    exit 0
    """)

    write_exec(Path.join(bin, "avdmanager"), """
    #!/bin/sh
    if [ -n "$FAKE_AVDMANAGER_FAIL" ]; then echo "avd fail"; exit 1; fi
    exit 0
    """)

    write_exec(Path.join(bin, "sdkmanager"), """
    #!/bin/sh
    if [ -n "$FAKE_SDKMANAGER_FAIL" ]; then echo "sdk fail"; exit 1; fi
    exit 0
    """)

    write_exec(Path.join(bin, "adb"), "#!/bin/sh\necho 1\nexit 0\n")
    write_exec(Path.join(bin, "pgrep"), "#!/bin/sh\necho 12345\nexit 0\n")

    sdk = Path.join(tmp, "sdk")
    File.mkdir_p!(Path.join([sdk, "system-images", "android-28", "google_apis", "arm64-v8a"]))
    File.mkdir_p!(Path.join([sdk, "system-images", "android-35", "google_apis", "arm64-v8a"]))
    write_exec(Path.join([sdk, "emulator", "emulator"]), "#!/bin/sh\nexit 0\n")

    System.put_env("PATH", bin <> ":" <> (old_env["PATH"] || ""))
    System.put_env("ANDROID_HOME", sdk)

    on_exit(fn ->
      for {k, v} <- old_env do
        if v, do: System.put_env(k, v), else: System.delete_env(k)
      end

      File.rm_rf!(tmp)
    end)

    {:ok, tmp: tmp, bin: bin, sdk: sdk}
  end

  test "device manager iOS create/destroy success and error branches" do
    assert {:ok, device} = DeviceManager.create_ios("run1", :ios_min)
    assert device.sim_id == "12345678-1234-1234-1234-123456789012"
    assert :ok == DeviceManager.destroy_ios(device)

    System.put_env("FAKE_XCRUN_NO_RUNTIME", "1")
    assert {:ok, _} = DeviceManager.create_ios("run2", :ios_max)
    System.delete_env("FAKE_XCRUN_NO_RUNTIME")

    System.put_env("FAKE_XCRUN_BAD_CREATE", "1")
    assert {:error, msg} = DeviceManager.create_ios("run3", :ios_min)
    assert msg =~ "Unexpected simctl create output"
    System.delete_env("FAKE_XCRUN_BAD_CREATE")

    System.put_env("FAKE_XCRUN_FAIL", "1")
    assert {:error, _} = DeviceManager.create_ios("run4", :ios_min)
    System.delete_env("FAKE_XCRUN_FAIL")
  end

  test "device manager Android create/destroy and error branches" do
    assert {:ok, device} = DeviceManager.create_android("run1", 0, :android_min)
    assert device.avd_name == "dala_onboarding_run1_android_min"
    assert device.adb_serial == "emulator-5554"
    assert :ok == DeviceManager.destroy_android(%{device | os_pid: nil})

    System.put_env("FAKE_AVDMANAGER_FAIL", "1")
    assert {:error, msg} = DeviceManager.create_android("run2", 1, :android_min)
    assert msg =~ "avdmanager create avd failed"
    System.delete_env("FAKE_AVDMANAGER_FAIL")

    System.put_env("FAKE_SDKMANAGER_FAIL", "1")
    System.put_env("ANDROID_HOME", "/nonexistent/android/sdk")
    assert {:error, msg2} = DeviceManager.create_android("run3", 2, :android_min)
    assert msg2 =~ "sdkmanager failed"
    System.delete_env("FAKE_SDKMANAGER_FAIL")
  end

  test "onboarding case helpers and assertions", %{tmp: tmp} do
    ws = Workspace.create("case_#{System.unique_integer([:positive])}")
    ws = Workspace.set_project(ws, "my_app")
    File.mkdir_p!(ws.project_dir)
    File.mkdir_p!(Path.join(ws.project_dir, "lib"))
    File.write!(Path.join(ws.project_dir, "lib/foo.ex"), "defmodule Foo do end\n")

    ok = Case.shell("echo hello", ws)
    assert Shell.success?(ok)
    assert ok.output =~ "hello"
    assert File.exists?(Path.join(ws.logs_dir, "echo_hello.log"))

    ok2 = Case.shell_project("echo project", ws)
    assert Shell.success?(ok2)

    assert Case.assert_success(ok) == ok
    assert Case.assert_output(ok, "hello") == ok
    assert Case.refute_output(ok, "nope") == ok

    assert_raise ExUnit.AssertionError, fn -> Case.assert_output(ok, "missing") end
    assert_raise ExUnit.AssertionError, fn -> Case.refute_output(ok, "hello") end

    assert_raise RuntimeError, fn -> Case.assert_success(shell_result(2, "bad")) end

    assert Case.assert_file(ws, "my_app/lib/foo.ex") =~ "foo.ex"
    assert_raise ExUnit.AssertionError, fn -> Case.assert_file(ws, "missing.ex") end
    assert Case.assert_dir(ws, "my_app/lib") =~ "lib"
    assert_raise ExUnit.AssertionError, fn -> Case.assert_dir(ws, "missing") end
    assert Case.assert_file_contains(ws, "my_app/lib/foo.ex", "defmodule") =~ "Foo"

    assert_raise ExUnit.AssertionError, fn ->
      Case.assert_file_contains(ws, "my_app/lib/foo.ex", "nope")
    end

    assert Case.refute_file_contains(ws, "my_app/lib/foo.ex", "nope") =~ "Foo"

    assert_raise ExUnit.AssertionError, fn ->
      Case.refute_file_contains(ws, "my_app/lib/foo.ex", "Foo")
    end

    assert is_struct(Case.assert_doctor_pass(shell_result(0, "✓ dala_dir"), "dala_dir"), Shell)
    assert is_struct(Case.assert_doctor_fail(shell_result(0, "✗ dala_dir"), "dala_dir"), Shell)
    assert is_struct(Case.assert_doctor_warn(shell_result(0, "⚠ dala_dir"), "dala_dir"), Shell)

    assert_raise RuntimeError, ~r/call Workspace.set_project/, fn ->
      Case.configure_dala_exs(%Workspace{project_dir: nil})
    end

    assert Case.configure_dala_exs(ws) == ws
    assert File.read!(Path.join(ws.project_dir, "dala.exs")) =~ "dala_dir"

    assert :ok == Case.mark_passed()
    {:ok, agent} = Agent.start_link(fn -> false end)
    Process.put(:onboarding_passed_agent, agent)
    assert :ok == Case.mark_passed()
    assert Agent.get(agent, & &1) == true
    Process.delete(:onboarding_passed_agent)
    Agent.stop(agent)

    Workspace.destroy(ws)
    File.mkdir_p!(tmp)
  end

  test "failure injector all injectors and undo callbacks", %{tmp: _tmp} do
    ws = Workspace.create("fi_#{System.unique_integer([:positive])}")
    ws = Workspace.set_project(ws, "my_app")
    File.mkdir_p!(Path.join([ws.project_dir, "lib", "my_app"]))
    home = Path.join([ws.project_dir, "lib/my_app/home_screen.ex"])
    File.write!(home, "def mount(_params, _session, socket) do\nend\n")
    app = Path.join([ws.project_dir, "lib/my_app/app.ex"])
    File.write!(app, "Dala.Dist.ensure_started(ctx)\n")
    dala_exs = Path.join(ws.project_dir, "dala.exs")
    File.write!(dala_exs, "import Config\nconfig :dala_dev, dala_dir: \"old\"\n")
    beam = Path.join([ws.project_dir, "test.beam"])
    File.write!(beam, "ok")

    {:ok, undo} = FailureInjector.empty_otp_cache(ws, :ios)
    assert undo.() == :ok
    {:ok, undo2} = FailureInjector.empty_otp_cache(ws, :android)
    assert undo2.() == :ok

    assert {:ok, %{"dala_OTP_BASE_URL" => _}} = FailureInjector.bad_download_url()
    assert {:ok, %{"PATH" => _}} = FailureInjector.fake_old_elixir(ws)
    assert {:ok, %{"PATH" => _}} = FailureInjector.hide_tool(ws, "elixir")

    {:ok, undo_beam} = FailureInjector.corrupt_beam(beam)
    assert File.read!(beam) =~ "NOTBEAM"
    assert undo_beam.() == :ok

    {:ok, undo_lib} = FailureInjector.stale_elixir_lib(ws)
    assert File.read!(dala_exs) =~ "elixir_lib"
    assert undo_lib.() == :ok

    {:ok, undo_dir} = FailureInjector.stale_dala_dir(ws)
    assert File.read!(dala_exs) =~ "/nonexistent/moved/dala-old"
    assert undo_dir.() == :ok

    {:ok, undo_mount} = FailureInjector.inject_mount_hang(ws)
    assert File.read!(home) =~ "Process.sleep(:infinity)"
    assert undo_mount.() == :ok

    {:ok, undo_compile} = FailureInjector.inject_compile_error(ws, :home_screen)
    assert File.read!(home) =~ "syntax error"
    assert undo_compile.() == :ok

    {:ok, undo_dist} = FailureInjector.remove_dist_start(ws)
    refute File.read!(app) =~ "ensure_started"
    assert undo_dist.() == :ok

    Workspace.destroy(ws)
  end
end

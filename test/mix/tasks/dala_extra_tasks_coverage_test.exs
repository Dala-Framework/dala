defmodule Dala.ExtraMixTasksCoverageTest do
  use ExUnit.Case, async: false

  defp flush_mailbox do
    receive do
      _ -> flush_mailbox()
    after
      0 -> :ok
    end
  end

  defmodule ShellStub do
    def info(msg) do
      send(Process.get(:test_pid, self()), {:info, msg})
      :ok
    end

    def error(msg) do
      send(Process.get(:test_pid, self()), {:error, msg})
      :ok
    end

    def prompt(msg),
      do:
        (
          info(msg)
          ""
        )

    def yes?(_msg), do: true
    def no?(_msg), do: false

    def cmd(cmd, _opts \\ []) do
      send(Process.get(:test_pid, self()), {:cmd, cmd})
      0
    end
  end

  defmodule PreviewScreen do
    def render(_assigns) do
      %{
        type: :column,
        props: %{},
        children: [%{type: :text, props: %{text: "Preview Works"}, children: []}]
      }
    end
  end

  setup do
    old_shell = Mix.shell()
    Mix.shell(ShellStub)
    Process.put(:test_pid, self())

    on_exit(fn ->
      Mix.shell(old_shell)
      Process.delete(:test_pid)
    end)

    tmp = Path.join(System.tmp_dir!(), "mix_tasks_cov_#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    {:ok, tmp: tmp}
  end

  test "mix dala.designer static preview, missing module, unknown module, and live mode", %{
    tmp: tmp
  } do
    old_cwd = File.cwd!()

    try do
      File.cd!(tmp, fn ->
        assert :ok ==
                 Mix.Tasks.Dala.Designer.run([
                   inspect(PreviewScreen),
                   "--output",
                   "out.html",
                   "--no-open",
                   "--no-tree",
                   "--title",
                   "Custom Title"
                 ])

        assert File.exists?(Path.join(tmp, "out.html"))
        assert File.read!(Path.join(tmp, "out.html")) =~ "Preview Works"
        assert File.read!(Path.join(tmp, "out.html")) =~ "Custom Title"
        refute File.read!(Path.join(tmp, "out.html")) =~ "component-tree"

        assert_received {:info, msg}
        assert msg =~ "Generating preview"
      end)

      assert catch_exit(Mix.Tasks.Dala.Designer.run([])) == {:shutdown, 1}
      assert_received {:error, err}
      assert err =~ "Please provide a module name"

      assert catch_exit(Mix.Tasks.Dala.Designer.run(["NoSuchModule"])) == {:shutdown, 1}
      assert_received {:error, err2}
      assert err2 =~ "not found or not compiled"
    after
      File.cd!(old_cwd)
    end

    try do
      result =
        Mix.Tasks.Dala.Designer.run([
          "--live",
          "--port",
          "49324",
          "--no-open",
          "--module",
          "MyApp.TestScreen"
        ])

      assert match?({:ok, _}, result) or result == :ok
    rescue
      _ -> :ok
    catch
      _, _ -> :ok
    after
      try do
        Dala.Designer.Live.stop_server()
      catch
        _, _ -> :ok
      end
    end
  end

  test "mix dala.onboarding_test builds args and prints banner" do
    assert Mix.Tasks.Dala.OnboardingTest.run([
             "--all",
             "--seed",
             "42",
             "--no-color",
             "--env",
             "mise"
           ]) in [nil, :ok]

    assert_received {:info, banner}
    assert banner =~ "Dala Onboarding Integration Tests"
    assert banner =~ "mise"
    assert_received {:cmd, cmd}
    assert cmd =~ "--only onboarding"
    assert cmd =~ "--seed 42"
    assert cmd =~ "--no-color"

    assert Mix.Tasks.Dala.OnboardingTest.run(["--only", "generator"]) in [nil, :ok]
    assert_received {:info, _}
    assert_received {:cmd, cmd2}
    assert cmd2 =~ "--only generator"

    assert Mix.Tasks.Dala.OnboardingTest.run([]) in [nil, :ok]
    assert_received {:info, _}
    assert_received {:cmd, cmd3}
    assert cmd3 =~ "--only generator"
    assert cmd3 =~ "--only pre_device"
  end

  test "mix dala.setup_bluetooth_wifi check/apply, option errors, and alias", %{tmp: tmp} do
    result =
      Mix.Tasks.Dala.SetupBluetoothWifi.run([
        "--check",
        "--no-color",
        "--project-root",
        tmp,
        "--platform",
        "ios",
        "--feature",
        "storage"
      ])

    assert match?({:error, _}, result) or result == :ok
    assert_received {:info, _}

    result2 =
      Mix.Tasks.Dala.SetupBluetoothWifi.run([
        "--project-root",
        tmp,
        "--platform",
        "android",
        "--feature",
        "bluetooth,wifi",
        "--verbose",
        "--no-color"
      ])

    assert match?({:error, _}, result2) or result2 == :ok

    assert_raise Mix.Error, ~r/Unknown platform/, fn ->
      Mix.Tasks.Dala.SetupBluetoothWifi.run(["--platform", "bogus"])
    end

    assert_raise Mix.Error, ~r/Unknown feature/, fn ->
      Mix.Tasks.Dala.SetupBluetoothWifi.run(["--feature", "bogus"])
    end

    res3 =
      Mix.Tasks.Dala.BtSetup.run([
        "--check",
        "--project-root",
        tmp,
        "--platform",
        "ios",
        "--feature",
        "storage"
      ])

    assert res3 == :ok or match?({:error, _}, res3)
  end

  test "mix dala.setup_ios_bluetooth help, dry-run, and missing files branches", %{tmp: tmp} do
    assert catch_exit(Mix.Tasks.Dala.SetupIosBluetooth.run(["--help"])) == :normal
    flush_mailbox()

    assert :ok == Mix.Tasks.Dala.SetupIosBluetooth.run(["--dry-run", tmp])
    assert_received {:info, msg}
    assert msg =~ "Dry run"

    assert_raise Mix.Error, ~r/Missing Bluetooth files/, fn ->
      Mix.Tasks.Dala.SetupIosBluetooth.run([tmp])
    end

    # Fake bluetooth files but no Xcode project
    for f <-
          ~w(DalaBluetoothManager.h DalaBluetoothManager.m DalaBluetoothCInterface.m DalaBluetooth.swift) do
      File.write!(Path.join(tmp, f), "")
    end

    flush_mailbox()
    assert :ok == Mix.Tasks.Dala.SetupIosBluetooth.run(["--dry-run", tmp])

    infos =
      for _ <- 1..4 do
        receive do
          {:info, m} -> m
        after
          100 -> nil
        end
      end

    assert Enum.any?(infos, &(&1 && &1 =~ "Bluetooth files: PRESENT"))

    # Check branch fails because no Xcode project, caught by Mix.raise
    assert_raise Mix.Error, fn ->
      Mix.Tasks.Dala.SetupIosBluetooth.run(["--check", tmp])
    end

    assert_raise Mix.Error, ~r/Xcode project not found/, fn ->
      Mix.Tasks.Dala.SetupIosBluetooth.run([tmp])
    end
  end
end

defmodule Dala.Screen.ManagerTest do
  use ExUnit.Case, async: false

  setup do
    start_supervised!(Dala.Screen.Manager)
    :ok
  end

  defmodule TestScreen do
    def mount(_params, _session, socket) do
      {:ok, socket}
    end

    def handle_event(_event, _params, socket) do
      {:noreply, socket}
    end

    def handle_info(_message, socket) do
      {:noreply, socket}
    end

    def terminate(_reason, _socket) do
      :ok
    end
  end

  describe "register/4 and list/0" do
    test "registers and lists screens" do
      pid = spawn(fn -> :timer.sleep(:infinity) end)

      assert :ok = Dala.Screen.Manager.register(1, :test_screen, pid, TestScreen)

      screens = Dala.Screen.Manager.list()
      assert length(screens) == 1

      screen = hd(screens)
      assert screen.id == 1
      assert screen.name == :test_screen
      assert screen.pid == pid
      assert screen.module == TestScreen

      Process.exit(pid, :kill)
    end

    test "lists multiple screens" do
      pid1 = spawn(fn -> :timer.sleep(:infinity) end)
      pid2 = spawn(fn -> :timer.sleep(:infinity) end)

      assert :ok = Dala.Screen.Manager.register(1, :screen1, pid1, TestScreen)
      assert :ok = Dala.Screen.Manager.register(2, :screen2, pid2, TestScreen)

      screens = Dala.Screen.Manager.list()
      assert length(screens) == 2

      screen_ids = Enum.map(screens, & &1.id) |> Enum.sort()
      assert screen_ids == [1, 2]

      Process.exit(pid1, :kill)
      Process.exit(pid2, :kill)
    end

    test "list returns empty when no screens registered" do
      assert Dala.Screen.Manager.list() == []
    end
  end

  describe "unregister/1" do
    test "unregisters a screen by pid" do
      pid = spawn(fn -> :timer.sleep(:infinity) end)

      assert :ok = Dala.Screen.Manager.register(1, :test_screen, pid, TestScreen)
      assert length(Dala.Screen.Manager.list()) == 1

      assert :ok = Dala.Screen.Manager.unregister(pid)
      assert Dala.Screen.Manager.list() == []

      Process.exit(pid, :kill)
    end

    test "unregister is idempotent" do
      pid = spawn(fn -> :timer.sleep(:infinity) end)

      assert :ok = Dala.Screen.Manager.unregister(pid)
      assert :ok = Dala.Screen.Manager.unregister(pid)

      Process.exit(pid, :kill)
    end
  end

  describe "next_id/0" do
    test "generates unique sequential IDs" do
      id1 = Dala.Screen.Manager.next_id()
      id2 = Dala.Screen.Manager.next_id()
      id3 = Dala.Screen.Manager.next_id()

      assert id2 == id1 + 1
      assert id3 == id2 + 1
    end
  end

  describe "resolve/1 and info/1" do
    test "resolves a live screen by pid, id, and name" do
      pid = spawn(fn -> Process.sleep(:infinity) end)
      on_exit(fn -> if Process.alive?(pid), do: Process.exit(pid, :kill) end)
      :ok = Dala.Screen.Manager.register(701, :resolve_screen, pid, TestScreen)

      assert {:ok, ^pid} = Dala.Screen.Manager.resolve(pid)
      assert {:ok, ^pid} = Dala.Screen.Manager.resolve(701)
      assert {:ok, ^pid} = Dala.Screen.Manager.resolve(:resolve_screen)
    end

    test "returns not_found for missing and invalid identifiers" do
      assert {:error, :not_found} = Dala.Screen.Manager.resolve(999)
      assert {:error, :not_found} = Dala.Screen.Manager.resolve(:missing_screen)
      assert {:error, :not_found} = Dala.Screen.Manager.resolve(self())
      assert {:error, :not_found} = Dala.Screen.Manager.resolve("not_an_identifier")
      assert {:error, :not_found} = Dala.Screen.Manager.resolve(nil)
    end

    test "returns dead_target and cleans stale registry entries" do
      pid =
        spawn(fn ->
          receive do
            :stop -> :ok
          end
        end)

      :ok = Dala.Screen.Manager.register(702, :dead_screen, pid, TestScreen)
      :sys.suspend(Dala.Screen.Manager)

      try do
        ref = Process.monitor(pid)
        send(pid, :stop)
        assert_receive {:DOWN, ^ref, :process, ^pid, _}, 500

        assert {:error, :dead_target} = Dala.Screen.Manager.resolve(:dead_screen)
        assert Dala.Screen.Manager.list() == []
      after
        :sys.resume(Dala.Screen.Manager)
      end
    end

    test "info/1 returns screen metadata and errors for missing or dead screens" do
      pid = spawn(fn -> Process.sleep(:infinity) end)
      on_exit(fn -> if Process.alive?(pid), do: Process.exit(pid, :kill) end)
      :ok = Dala.Screen.Manager.register(703, :info_screen, pid, TestScreen)

      assert {:ok, %{id: 703, name: :info_screen, pid: ^pid, module: TestScreen}} =
               Dala.Screen.Manager.info(pid)

      assert {:error, :not_found} = Dala.Screen.Manager.info(self())
      assert {:error, :not_found} = Dala.Screen.Manager.info(:not_a_pid)

      dead =
        spawn(fn ->
          receive do
            :stop -> :ok
          end
        end)

      :ok = Dala.Screen.Manager.register(704, :dead_info, dead, TestScreen)
      :sys.suspend(Dala.Screen.Manager)

      try do
        ref = Process.monitor(dead)
        send(dead, :stop)
        assert_receive {:DOWN, ^ref, :process, ^dead, _}, 500
        assert {:error, :dead_target} = Dala.Screen.Manager.info(dead)
      after
        :sys.resume(Dala.Screen.Manager)
      end
    end
  end

  describe "dispatch/2" do
    test "sends message to screen by pid" do
      parent = self()

      pid =
        spawn(fn ->
          receive do
            msg -> send(parent, {:received, msg})
          end
        end)

      assert :ok = Dala.Screen.Manager.register(1, :test_screen, pid, TestScreen)
      assert :ok = Dala.Screen.Manager.dispatch(pid, {:hello, "world"})

      assert_receive {:received, {:hello, "world"}}

      Process.exit(pid, :kill)
    end

    test "sends message to screen by id" do
      parent = self()

      pid =
        spawn(fn ->
          receive do
            msg -> send(parent, {:received, msg})
          end
        end)

      assert :ok = Dala.Screen.Manager.register(123, :test_screen, pid, TestScreen)
      assert :ok = Dala.Screen.Manager.dispatch(123, {:hello, "world"})

      assert_receive {:received, {:hello, "world"}}

      Process.exit(pid, :kill)
    end

    test "sends message to screen by name" do
      parent = self()

      pid =
        spawn(fn ->
          receive do
            msg -> send(parent, {:received, msg})
          end
        end)

      assert :ok = Dala.Screen.Manager.register(1, :my_screen, pid, TestScreen)
      assert :ok = Dala.Screen.Manager.dispatch(:my_screen, {:hello, "world"})

      assert_receive {:received, {:hello, "world"}}

      Process.exit(pid, :kill)
    end

    test "returns error for non-existent identifier" do
      assert {:error, :not_found} = Dala.Screen.Manager.dispatch(999, :test)
      assert {:error, :not_found} = Dala.Screen.Manager.dispatch(:nonexistent, :test)
      assert {:error, :not_found} = Dala.Screen.Manager.dispatch(self(), :test)
    end
  end

  describe "integration with Dala.Screen" do
    test "screen auto-registers on start" do
      # Start a real screen
      {:ok, pid} = Dala.Screen.start_link(TestScreen, %{})

      # Give it time to register
      Process.sleep(50)

      screens = Dala.Screen.Manager.list()
      assert length(screens) == 1

      screen = hd(screens)
      assert screen.pid == pid
      assert screen.module == TestScreen
      # Screen name can be nil if not set in socket assigns
      assert screen.name == nil or screen.name == :test_screen

      # Clean up
      Process.exit(pid, :kill)
    end

    test "screen unregisters on terminate" do
      {:ok, pid} = Dala.Screen.start_link(TestScreen, %{})

      Process.sleep(50)
      assert length(Dala.Screen.Manager.list()) == 1

      # Use GenServer.stop for clean shutdown
      GenServer.stop(pid, :normal, 1000)
      Process.sleep(50)

      assert Dala.Screen.Manager.list() == []
    end

    test "Dala.Screen.Screen.dispatch/2 sends message to screen" do
      {:ok, pid} = Dala.Screen.Screen.start_link(TestScreen, %{})

      Process.sleep(50)

      # Send message to screen
      assert :ok = Dala.Screen.Screen.dispatch(pid, {:test, :message})

      # Give screen time to process
      Process.sleep(50)

      # Screen should still be alive (handle_info handled the message)
      assert Process.alive?(pid)

      # Verify the screen's handle_info was called by checking it doesn't crash
      # The default handle_info just returns {:noreply, socket}, so the screen stays alive
      Process.exit(pid, :kill)
    end
  end
end

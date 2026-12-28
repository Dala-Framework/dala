defmodule Dala.Screen.DispatchContractTest do
  use ExUnit.Case, async: false

  alias Dala.Message
  alias Dala.Screen.Manager

  defmodule NamedScreen do
    use Dala.Screen, event_delivery: :legacy

    def mount(_params, _session, socket) do
      {:ok, Dala.Socket.assign(socket, :name, :dispatch_contract_screen)}
    end

    def render(_assigns), do: %{type: :column, props: %{}, children: []}

    def handle_info(_message, socket), do: {:noreply, socket}
  end

  setup do
    start_supervised!(Dala.Screen.Manager)
    :ok
  end

  defp message(overrides \\ []) do
    attrs =
      Keyword.merge(
        [
          kind: :dispatch,
          source: [kind: :service, id: :worker],
          channel: {:worker, :sync},
          event: :start
        ],
        overrides
      )

    Message.new!(attrs)
  end

  defp register_receiver(id, name) do
    parent = self()

    pid =
      spawn(fn ->
        loop = fn loop ->
          receive do
            :stop ->
              :ok

            msg ->
              send(parent, {:received, msg})
              loop.(loop)
          end
        end

        loop.(loop)
      end)

    :ok = Manager.register(id, name, pid, NamedScreen)
    on_exit(fn -> if Process.alive?(pid), do: send(pid, :stop) end)
    pid
  end

  test "dispatches contract envelopes to screens by name, id, and pid" do
    pid = register_receiver(101, :contract_screen)

    msg_by_name = message(event: :by_name)
    assert :ok = Manager.dispatch(:contract_screen, msg_by_name)
    assert_receive {:received, {:dala_message, ^msg_by_name}}, 500

    msg_by_id = message(event: :by_id)
    assert :ok = Manager.dispatch(101, msg_by_id)
    assert_receive {:received, {:dala_message, ^msg_by_id}}, 500

    msg_by_pid = message(event: :by_pid)
    assert :ok = Manager.dispatch(pid, msg_by_pid)
    assert_receive {:received, {:dala_message, ^msg_by_pid}}, 500
  end

  test "raw term dispatch stays unchanged" do
    _pid = register_receiver(102, :raw_screen)

    assert :ok = Manager.dispatch(:raw_screen, {:raw, "message"})
    assert_receive {:received, {:raw, "message"}}, 500
  end

  test "invalid messages are rejected and never delivered" do
    _pid = register_receiver(103, :invalid_screen)
    malformed = %{message() | event: nil}

    assert {:error, {:invalid_event, nil}} = Manager.dispatch(:invalid_screen, malformed)

    assert {:error, {:invalid_event, nil}} =
             Manager.dispatch(:invalid_screen, {:dala_message, malformed})

    refute_receive {:received, _}, 50
    assert length(Manager.list()) == 1
  end

  test "unknown and dead targets return deterministic errors" do
    assert {:error, :not_found} = Manager.dispatch(:missing_screen, message())
    assert {:error, :not_found} = Manager.dispatch(999, message())
    assert {:error, :not_found} = Manager.dispatch(spawn(fn -> :ok end), message())

    parent = self()

    dead =
      spawn(fn ->
        send(parent, :started)

        receive do
          :stop -> :ok
        end
      end)

    assert_receive :started
    :ok = Manager.register(104, :dead_screen, dead, NamedScreen)
    send(dead, :stop)

    wait_until(fn -> not Process.alive?(dead) end)

    assert {:error, reason} = Manager.dispatch(:dead_screen, message())
    assert reason in [:dead_target, :not_found]
    assert {:error, :not_found} = Manager.dispatch(:dead_screen, message())
    assert {:error, reason_by_id} = Manager.dispatch(104, message())
    assert reason_by_id in [:dead_target, :not_found]
    assert {:error, :not_found} = Manager.dispatch(104, message())
  end

  test "terminated screens are no longer addressable" do
    {:ok, pid} = Dala.Screen.start_link(NamedScreen, %{})

    wait_until(fn ->
      Enum.any?(Manager.list(), fn screen -> screen.pid == pid end)
    end)

    GenServer.stop(pid, :normal)

    assert {:error, :not_found} = Manager.dispatch(:dispatch_contract_screen, message())
    assert {:error, :not_found} = Manager.dispatch(pid, message())
  end

  defp wait_until(fun, attempts \\ 50)

  defp wait_until(_fun, 0), do: flunk("condition never became true")

  defp wait_until(fun, attempts) do
    if fun.() do
      :ok
    else
      Process.sleep(10)
      wait_until(fun, attempts - 1)
    end
  end
end

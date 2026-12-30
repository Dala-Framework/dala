defmodule Dala.Message.DispatchTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Dala.Message

  defp message(overrides \\ []) do
    Message.new!(
      Keyword.merge(
        [
          kind: :dispatch,
          source: [kind: :service, id: :worker],
          channel: {:worker, :sync},
          event: :started,
          payload: %{n: 1}
        ],
        overrides
      )
    )
  end

  defp start_receiver(parent) do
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

    on_exit(fn -> if Process.alive?(pid), do: send(pid, :stop) end)
    pid
  end

  test "dispatches to a pid, registered name, and via tuple" do
    msg = message(event: :by_pid)
    pid = start_receiver(self())
    assert :ok = Message.dispatch(pid, msg)
    assert_receive {:received, {:dala_message, ^msg}}, 500

    named = start_receiver(self())
    true = Process.register(named, :dala_message_dispatch_worker)
    msg_named = message(event: :by_name)
    assert :ok = Message.dispatch(:dala_message_dispatch_worker, msg_named)
    assert_receive {:received, {:dala_message, ^msg_named}}, 500

    registry = Dala.Message.DispatchTest.Registry
    start_supervised!({Registry, keys: :unique, name: registry})
    parent = self()

    via_pid =
      spawn(fn ->
        Registry.register(registry, :worker, nil)
        send(parent, :registered)

        receive do
          :stop -> :ok
          msg -> send(parent, {:received, msg})
        end
      end)

    on_exit(fn -> if Process.alive?(via_pid), do: send(via_pid, :stop) end)
    assert_receive :registered, 500
    msg_via = message(event: :by_via)
    assert :ok = Message.dispatch({:via, Registry, {registry, :worker}}, msg_via)
    assert_receive {:received, {:dala_message, ^msg_via}}, 500
  end

  test "builds envelopes from attributes and accepts envelope tuples" do
    attrs = [
      kind: :dispatch,
      source: [kind: :ui, id: __MODULE__],
      channel: "topic",
      event: :from_attrs
    ]

    assert :ok = Message.dispatch(self(), attrs)
    assert_received {:dala_message, %Message{event: :from_attrs}}

    msg = message(event: :from_envelope)

    assert :ok = Message.dispatch(self(), {:dala_message, msg})
    assert_received {:dala_message, ^msg}
  end

  test "invalid messages are rejected without delivery" do
    malformed = %{message() | event: nil}

    assert {:error, {:invalid_event, nil}} = Message.dispatch(self(), malformed)
    assert {:error, :invalid_message} = Message.dispatch(self(), :not_a_message)
    assert {:error, :missing_source} = Message.dispatch(self(), event: :incomplete)
    refute_received {:dala_message, _}
  end

  describe "{:screen, identifier} targets" do
    setup do
      start_supervised!(Dala.Screen.Manager)
      :ok
    end

    defp register_screen(id, name, pid) do
      :ok = Dala.Screen.Manager.register(id, name, pid, __MODULE__)
      pid
    end

    test "resolves screens by name, id, and pid" do
      by_name = start_receiver(self())
      register_screen(801, :dispatch_by_name, by_name)
      msg_name = message(event: :by_screen_name)
      assert :ok = Message.dispatch({:screen, :dispatch_by_name}, msg_name)
      assert_receive {:received, {:dala_message, ^msg_name}}, 500

      by_id = start_receiver(self())
      register_screen(802, :dispatch_by_id, by_id)
      msg_id = message(event: :by_screen_id)
      assert :ok = Message.dispatch({:screen, 802}, msg_id)
      assert_receive {:received, {:dala_message, ^msg_id}}, 500

      by_pid = start_receiver(self())
      register_screen(803, :dispatch_by_pid, by_pid)
      msg_pid = message(event: :by_screen_pid)
      assert :ok = Message.dispatch({:screen, by_pid}, msg_pid)
      assert_receive {:received, {:dala_message, ^msg_pid}}, 500
    end

    test "returns not_found and dead_target errors without crashing emit" do
      msg = message(event: :missing_screen)

      assert {:error, :not_found} = Message.dispatch({:screen, :missing_screen}, msg)
      assert {:error, :not_found} = Message.dispatch({:screen, 999_999}, msg)
      assert {:error, :not_found} = Message.dispatch({:screen, spawn(fn -> :ok end)}, msg)

      dead = spawn(fn -> :ok end)
      Process.sleep(10)
      register_screen(804, :dead_screen, dead)
      assert {:error, :dead_target} = Message.dispatch({:screen, :dead_screen}, msg)

      log =
        capture_log(fn ->
          assert :ok = Message.emit({:screen, :missing_screen}, msg)
          assert :ok = Message.emit({:screen, :dead_screen}, msg)
        end)

      assert log =~ "[Dala.Message] dropping message"
      refute_received {:dala_message, _}
    end

    test "leaves non-screen targets on the existing resolution path" do
      receiver = start_receiver(self())
      msg = message(event: :direct_pid)
      assert :ok = Message.dispatch(receiver, msg)
      assert_receive {:received, {:dala_message, ^msg}}, 500

      assert {:error, {:not_registered, :never_registered_dala_target}} =
               Message.dispatch(:never_registered_dala_target, msg)
    end
  end

  test "unknown, dead, and invalid targets fail safely and emit logs and drops" do
    msg = message()
    dead = spawn(fn -> :ok end)
    Process.sleep(10)

    assert {:error, {:not_registered, :never_registered_dala_target}} =
             Message.dispatch(:never_registered_dala_target, msg)

    assert {:error, :dead_pid} = Message.dispatch(dead, msg)
    assert {:error, {:invalid_target, 123}} = Message.dispatch(123, msg)

    log =
      capture_log(fn ->
        assert :ok = Message.emit(:never_registered_dala_target, msg)
        assert :ok = Message.emit(dead, msg)
        assert :ok = Message.emit(123, msg)
      end)

    assert log =~ "[Dala.Message] dropping message"
  end
end

defmodule Dala.Screen.FacadeMessagingTest do
  use ExUnit.Case, async: false

  alias Dala.Message
  alias Dala.Message.Source
  alias Dala.Message.Trace
  alias Dala.Screen.Manager

  defmodule ReceiverScreen do
    def mount(_params, _session, socket), do: {:ok, socket}
    def render(_assigns), do: %{}
    def handle_info(_message, socket), do: {:noreply, socket}
  end

  setup do
    Trace.stop()
    on_exit(fn -> Trace.stop() end)
    start_supervised!(Manager)
    :ok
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

    :ok = Manager.register(id, name, pid, ReceiverScreen)
    on_exit(fn -> if Process.alive?(pid), do: send(pid, :stop) end)
    pid
  end

  defp send_from_screen(screen_id, screen_name, target, event, payload, opts) do
    parent = self()

    sender =
      spawn(fn ->
        send(parent, {:sender_pid, self()})

        receive do
          :go ->
            result = Dala.Screen.send_message(target, event, payload, opts)
            send(parent, {:send_result, result})
        end
      end)

    :ok = Manager.register(screen_id, screen_name, sender, ReceiverScreen)
    on_exit(fn -> if Process.alive?(sender), do: Process.exit(sender, :kill) end)
    assert_receive {:sender_pid, ^sender}, 500
    send(sender, :go)
    assert_receive {:send_result, result}, 500
    {sender, result}
  end

  describe "Dala.Screen.dispatch/2" do
    test "dispatches raw terms and validated messages by name, id, and pid" do
      pid = register_receiver(101, :facade_dispatch_screen)

      assert :ok = Dala.Screen.dispatch(:facade_dispatch_screen, {:raw, :by_name})
      assert_receive {:received, {:raw, :by_name}}, 500

      assert :ok = Dala.Screen.dispatch(101, {:raw, :by_id})
      assert_receive {:received, {:raw, :by_id}}, 500

      assert :ok = Dala.Screen.dispatch(pid, {:raw, :by_pid})
      assert_receive {:received, {:raw, :by_pid}}, 500

      msg = Message.new!(kind: :dispatch, source: [id: :worker], channel: "t", event: :ping)
      assert :ok = Dala.Screen.dispatch(:facade_dispatch_screen, msg)
      assert_receive {:received, {:dala_message, ^msg}}, 500
    end

    test "returns validation and lookup errors without delivery" do
      _pid = register_receiver(102, :facade_error_screen)

      malformed = %{
        Message.new!(kind: :dispatch, source: [id: :w], channel: "t", event: :x)
        | event: nil
      }

      assert {:error, {:invalid_event, nil}} =
               Dala.Screen.dispatch(:facade_error_screen, malformed)

      assert {:error, :not_found} = Dala.Screen.dispatch(:missing_screen, :hello)
      assert {:error, :not_found} = Dala.Screen.dispatch(999, :hello)
      refute_receive {:received, _}, 50
    end
  end

  describe "Dala.Screen.send_message/3-4" do
    test "sends a dispatch message from a screen with default screen source" do
      target = register_receiver(201, :facade_send_target)

      {sender_pid, result} =
        send_from_screen(202, :facade_sender_screen, :facade_send_target, :hello, %{n: 1}, [])

      assert result == :ok

      assert_receive {:received,
                      {:dala_message,
                       %Message{
                         kind: :dispatch,
                         source: %Source{kind: :ui, id: :facade_sender_screen, pid: ^sender_pid},
                         channel: {:screen, :dispatch},
                         event: :hello,
                         payload: %{n: 1},
                         meta: %{}
                       }}},
                     500

      assert Process.alive?(target)
    end

    test "sends to a screen by name, id, and pid" do
      pid = register_receiver(203, :facade_send_bytes)

      assert :ok = Dala.Screen.send_message(:facade_send_bytes, :by_name, %{v: 1})

      assert_receive {:received, {:dala_message, %Message{event: :by_name, payload: %{v: 1}}}},
                     500

      assert :ok = Dala.Screen.send_message(203, :by_id, %{v: 2})

      assert_receive {:received, {:dala_message, %Message{event: :by_id, payload: %{v: 2}}}},
                     500

      assert :ok = Dala.Screen.send_message(pid, :by_pid, %{v: 3})

      assert_receive {:received, {:dala_message, %Message{event: :by_pid, payload: %{v: 3}}}},
                     500
    end

    test "supports source, channel, and metadata overrides" do
      _pid = register_receiver(204, :facade_overrides)
      source = %Source{kind: :device, id: :gps, pid: nil}

      assert :ok =
               Dala.Screen.send_message(:facade_overrides, :located, %{lat: 1},
                 source: source,
                 channel: {:device, :location},
                 meta: %{trace_id: "t-1", correlation_id: "old"},
                 reply_to: :reply_target,
                 correlation_id: "new"
               )

      assert_receive {:received,
                      {:dala_message,
                       %Message{
                         source: ^source,
                         channel: {:device, :location},
                         event: :located,
                         payload: %{lat: 1},
                         meta: %{
                           trace_id: "t-1",
                           reply_to: :reply_target,
                           correlation_id: "new"
                         }
                       }}},
                     500
    end

    test "returns validation and lookup errors without delivery" do
      _pid = register_receiver(205, :facade_send_errors)

      assert {:error, {:invalid_event, "bad"}} =
               Dala.Screen.send_message(:facade_send_errors, "bad")

      assert {:error, {:invalid_event, nil}} =
               Dala.Screen.send_message(:facade_send_errors, nil)

      assert {:error, {:invalid_meta, []}} =
               Dala.Screen.send_message(:facade_send_errors, :hello, nil, meta: [])

      assert {:error, :invalid_options} =
               Dala.Screen.send_message(:facade_send_errors, :hello, nil, :bad)

      assert {:error, :not_found} =
               Dala.Screen.send_message(:missing_screen, :hello)

      refute_receive {:received, _}, 50
    end

    test "reports dead target errors for stale screen entries" do
      pid =
        spawn(fn ->
          receive do
            :stop -> :ok
          end
        end)

      :ok = Manager.register(206, :facade_dead_screen, pid, ReceiverScreen)
      :sys.suspend(Manager)

      try do
        ref = Process.monitor(pid)
        send(pid, :stop)
        assert_receive {:DOWN, ^ref, :process, ^pid, _}, 500

        assert {:error, :dead_target} =
                 Dala.Screen.send_message(:facade_dead_screen, :hello)
      after
        :sys.resume(Manager)
      end

      refute_receive {:received, _}, 50
    end

    test "traces one entry per delivered message and none on failures" do
      Trace.start()
      Trace.subscribe()
      _pid = register_receiver(207, :facade_trace_screen)

      assert :ok =
               Dala.Screen.send_message(:facade_trace_screen, :traced, %{n: 1},
                 correlation_id: "c-1"
               )

      assert_receive {:received, {:dala_message, %Message{} = delivered}}, 500
      assert_receive {:dala_message_trace, ^delivered}, 500
      assert delivered.event == :traced
      assert delivered.payload == %{n: 1}
      assert delivered.meta.correlation_id == "c-1"
      refute_receive {:dala_message_trace, _}, 50

      assert {:error, {:invalid_event, nil}} =
               Dala.Screen.send_message(:facade_trace_screen, nil)

      assert {:error, :not_found} =
               Dala.Screen.send_message(:missing_trace_screen, :traced)

      refute_receive {:dala_message_trace, _}, 50
    end
  end
end

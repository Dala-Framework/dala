defmodule Dala.Message.SendReplyTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Dala.Message
  alias Dala.Message.Source
  alias Dala.Message.Trace
  alias Dala.Screen.Manager

  setup do
    Trace.stop()
    on_exit(fn -> Trace.stop() end)
    start_supervised!(Manager)
    :ok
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

  defp start_replying_worker(parent) do
    pid =
      spawn(fn ->
        receive do
          {:dala_message, msg} ->
            send(parent, {:worker_received, msg})
            result = Message.reply(msg, :pong, %{ok: true})
            send(parent, {:reply_result, result})
        end
      end)

    on_exit(fn -> if Process.alive?(pid), do: Process.exit(pid, :kill) end)
    pid
  end

  describe "send/3-4" do
    test "builds a dispatch message with default source, channel, and payload" do
      pid = self()

      assert :ok = Message.send(self(), :ping, %{n: 1})

      assert_receive {:dala_message,
                      %Message{
                        kind: :dispatch,
                        source: %Source{kind: :service, id: :process, pid: ^pid},
                        channel: {:dispatch, :direct},
                        event: :ping,
                        payload: %{n: 1},
                        meta: %{}
                      }}
    end

    test "supports source, channel, and metadata overrides" do
      assert :ok =
               Message.send(self(), :ping, nil,
                 source_id: :worker,
                 source_kind: :service,
                 channel: {:worker, :sync},
                 meta: %{trace_id: "t-1", correlation_id: "old"},
                 correlation_id: "new",
                 reply_to: :reply_target
               )

      assert_receive {:dala_message,
                      %Message{
                        source: %Source{kind: :service, id: :worker},
                        channel: {:worker, :sync},
                        event: :ping,
                        payload: nil,
                        meta: %{
                          trace_id: "t-1",
                          correlation_id: "new",
                          reply_to: :reply_target
                        }
                      }}
    end

    test "rejects invalid event, metadata, options, and targets without delivery" do
      assert {:error, {:invalid_event, "bad"}} = Message.send(self(), "bad")
      assert {:error, {:invalid_event, nil}} = Message.send(self(), nil)
      assert {:error, {:invalid_meta, []}} = Message.send(self(), :ping, nil, meta: [])
      assert {:error, :invalid_options} = Message.send(self(), :ping, nil, :not_a_list)
      assert {:error, :not_found} = Message.send({:screen, :missing_screen}, :ping)
      refute_received {:dala_message, _}
    end

    test "sends to a registered screen through {:screen, identifier}" do
      receiver = start_receiver(self())
      :ok = Manager.register(601, :send_screen_target, receiver, __MODULE__)

      assert :ok = Message.send({:screen, :send_screen_target}, :hello, %{n: 1})

      assert_receive {:received, {:dala_message, %Message{event: :hello, payload: %{n: 1}}}},
                     500
    end
  end

  describe "reply/3-4" do
    test "replies to a request from another process preserving correlation id" do
      worker = start_replying_worker(self())

      assert :ok =
               Message.send(worker, :ping, %{n: 1},
                 reply_to: self(),
                 correlation_id: "corr-123"
               )

      assert_receive {:worker_received,
                      %Message{
                        event: :ping,
                        payload: %{n: 1},
                        meta: %{correlation_id: "corr-123"}
                      }},
                     500

      assert_receive {:reply_result, :ok}, 500

      assert_receive {:dala_message,
                      %Message{
                        kind: :dispatch,
                        event: :pong,
                        payload: %{ok: true},
                        channel: {:dispatch, :direct},
                        meta: %{correlation_id: "corr-123"}
                      }},
                     500

      refute_receive {:dala_message, %Message{event: :pong}}, 50
    end

    test "replies through a {:screen, identifier} target" do
      receiver = start_receiver(self())
      :ok = Manager.register(602, :reply_screen_target, receiver, __MODULE__)

      request =
        Message.new!(
          kind: :dispatch,
          source: [kind: :service, id: :worker],
          channel: {:worker, :sync},
          event: :request,
          meta: %{reply_to: {:screen, :reply_screen_target}, correlation_id: "corr-screen"}
        )

      assert :ok = Message.reply(request, :response, %{status: :ok})

      assert_receive {:received,
                      {:dala_message,
                       %Message{
                         channel: {:worker, :sync},
                         event: :response,
                         payload: %{status: :ok},
                         meta: %{correlation_id: "corr-screen"}
                       }}},
                     500
    end

    test "applies opts meta and explicit reply options" do
      request =
        Message.new!(
          kind: :dispatch,
          source: [kind: :service, id: :worker],
          channel: "topic",
          event: :request,
          meta: %{reply_to: self(), correlation_id: "original"}
        )

      assert :ok =
               Message.reply(request, :response, nil,
                 meta: %{extra: true, correlation_id: "from_meta"},
                 correlation_id: "from_opt"
               )

      assert_receive {:dala_message,
                      %Message{
                        channel: "topic",
                        event: :response,
                        meta: %{extra: true, correlation_id: "from_opt"}
                      }}
    end

    test "rejects messages without reply-to metadata" do
      request =
        Message.new!(
          kind: :dispatch,
          source: [kind: :service, id: :worker],
          channel: "topic",
          event: :request
        )

      assert {:error, :missing_reply_to} = Message.reply(request, :response)
      refute_received {:dala_message, _}
      refute_received {:dala_message_trace, _}
    end

    test "rejects invalid originals and invalid metadata" do
      assert {:error, :not_a_message} = Message.reply(:not_a_message, :response)
      malformed = %{request_with_reply_to() | event: nil}
      assert {:error, {:invalid_event, nil}} = Message.reply(malformed, :response)

      assert {:error, {:invalid_meta, :bad}} =
               Message.reply(request_with_reply_to(), :response, nil, meta: :bad)

      refute_received {:dala_message, _}
    end
  end

  describe "tracing" do
    test "traces one entry per delivered send and reply and none on failures" do
      Trace.start()
      Trace.subscribe()

      assert :ok = Message.send(self(), :traced_send, %{n: 1}, correlation_id: "c-1")
      assert_receive {:dala_message, sent}, 500
      assert_receive {:dala_message_trace, ^sent}, 500
      refute_receive {:dala_message_trace, _}, 50

      request =
        Message.new!(
          kind: :dispatch,
          source: [kind: :service, id: :worker],
          channel: "topic",
          event: :request,
          meta: %{reply_to: self(), correlation_id: "c-2"}
        )

      assert :ok = Message.reply(request, :traced_reply, %{ok: true})
      assert_receive {:dala_message, reply}, 500
      assert reply.event == :traced_reply
      assert reply.meta.correlation_id == "c-2"
      assert_receive {:dala_message_trace, ^reply}, 500
      refute_receive {:dala_message_trace, _}, 50

      assert {:error, {:invalid_event, nil}} = Message.send(self(), nil)
      assert {:error, :missing_reply_to} = Message.reply(sent_without_reply_to(), :nope)
      refute_receive {:dala_message_trace, _}, 50
    end

    test "failed screen target send logs no trace" do
      Trace.start()
      Trace.subscribe()

      log =
        capture_log(fn ->
          assert {:error, :not_found} = Message.send({:screen, :missing_screen}, :hello)
          assert :ok = Message.emit({:screen, :missing_screen}, :hello)
        end)

      assert log =~ "[Dala.Message] dropping message"
      refute_receive {:dala_message_trace, _}, 50
    end
  end

  defp request_with_reply_to do
    Message.new!(
      kind: :dispatch,
      source: [kind: :service, id: :worker],
      channel: "topic",
      event: :request,
      meta: %{reply_to: self(), correlation_id: "c"}
    )
  end

  defp sent_without_reply_to do
    Message.new!(
      kind: :dispatch,
      source: [kind: :service, id: :worker],
      channel: "topic",
      event: :send
    )
  end
end

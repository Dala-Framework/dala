defmodule Dala.Message.TraceTest do
  use ExUnit.Case, async: false

  alias Dala.Message
  alias Dala.Message.Trace

  @bus Dala.Message.TraceTest.Bus

  defmodule EnvelopeScreen do
    use Dala.Screen, event_delivery: :legacy, message_delivery: :envelope

    def mount(params, _session, socket) do
      {:ok, Dala.Socket.assign(socket, :parent, params[:parent])}
    end

    def render(_assigns), do: %{type: :column, props: %{}, children: []}

    def handle_info(message, socket) do
      send(socket.assigns.parent, {:screen_got, message})
      {:noreply, socket}
    end
  end

  setup do
    Trace.stop()
    on_exit(fn -> Trace.stop() end)
    start_supervised!({Dala.PubSub, name: @bus})
    start_supervised!(Dala.Screen.Manager)
    :ok
  end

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

  test "tracing disabled stays silent and does not allocate a table" do
    assert :ets.whereis(:dala_message_trace) == :undefined

    msg = message(event: :silent)
    assert {:ok, _} = Dala.PubSub.publish(@bus, {:worker, :sync}, :silent, %{n: 1})
    assert :ok = Message.dispatch(self(), msg)
    assert_receive {:dala_message, ^msg}
    refute_receive {:dala_message_trace, _}, 50
    assert :ets.whereis(:dala_message_trace) == :undefined
  end

  test "enabled tracer observes published, dispatched, and ingested messages" do
    Trace.start()
    Trace.subscribe()

    assert {:ok, %Message{} = published} =
             Dala.PubSub.publish(@bus, {:worker, :sync}, :published, %{n: 2})

    assert_receive {:dala_message_trace, ^published}, 500
    assert published.kind == :pubsub
    assert published.source.kind == :service
    assert published.channel == {:worker, :sync}
    assert published.event == :published
    assert published.payload == %{n: 2}

    dispatched = message(event: :dispatched)
    assert :ok = Message.dispatch(self(), dispatched)
    assert_receive {:dala_message_trace, ^dispatched}, 500
    assert_receive {:dala_message, ^dispatched}, 500

    receiver = spawn(fn -> Process.sleep(:infinity) end)
    on_exit(fn -> Process.exit(receiver, :kill) end)
    :ok = Dala.Screen.Manager.register(701, :trace_screen, receiver, Dala.Screen.Screen)
    managed = message(event: :managed)
    assert :ok = Dala.Screen.Manager.dispatch(:trace_screen, managed)
    assert_receive {:dala_message_trace, ^managed}, 500

    {:ok, screen} = Dala.Screen.start_link(EnvelopeScreen, %{parent: self()})
    on_exit(fn -> if Process.alive?(screen), do: GenServer.stop(screen, :normal) end)
    send(screen, {:camera, :photo, %{path: "/tmp/trace.jpg"}})

    assert_receive {:dala_message_trace, %Message{} = ingested}, 500
    assert ingested.channel == {:platform, :camera}
    assert ingested.event == :photo
    assert ingested.payload == %{path: "/tmp/trace.jpg"}
    assert_receive {:screen_got, {:dala_message, ^ingested}}, 500
  end

  test "filters restrict traced messages by function or match fields" do
    Trace.start()
    Trace.subscribe(fn msg -> msg.channel == {:platform, :camera} end)

    camera = message(event: :photo, channel: {:platform, :camera})
    other = message(event: :granted, channel: {:platform, :permissions})

    :ok = Message.dispatch(self(), camera)
    :ok = Message.dispatch(self(), other)

    assert_receive {:dala_message_trace, ^camera}, 500
    refute_receive {:dala_message_trace, ^other}, 50

    Trace.unsubscribe()
    Trace.subscribe(channel: {:platform, :permissions})
    :ok = Message.dispatch(self(), other)
    assert_receive {:dala_message_trace, ^other}, 500
  end

  test "dead trace subscribers are cleaned up" do
    Trace.start()

    pid =
      spawn(fn ->
        Trace.subscribe()
        :ok
      end)

    Process.sleep(20)
    refute Process.alive?(pid)

    msg = message()
    :ok = Trace.broadcast(msg)
    assert :ets.lookup(:dala_message_trace, pid) == []
  end

  test "capture collects and drains traced messages" do
    collector = Trace.capture()
    msg = message(event: :captured)

    :ok = Message.dispatch(self(), msg)

    assert [^msg] = Trace.drain(collector)
    Trace.stop_capture(collector)
  end
end

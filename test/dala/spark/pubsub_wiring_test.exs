defmodule Dala.Spark.PubSubWiringTest do
  use ExUnit.Case, async: false

  alias Dala.Message

  @bus Dala.Spark.PubSubWiringTest.Bus

  defmodule RawScreen do
    use Dala.Screen, event_delivery: :legacy

    dala do
      pubsub do
        subscribe("chat:room",
          on_message: :handle_chat,
          pubsub: Dala.Spark.PubSubWiringTest.Bus
        )
      end

      screen name: :raw_pubsub do
        column do
          text("raw")
        end
      end
    end

    def mount(_params, _session, socket), do: {:ok, Dala.Socket.assign(socket, :last, nil)}

    def handle_chat(message, socket) do
      {:noreply, Dala.Socket.assign(socket, :last, message)}
    end
  end

  defmodule EnvelopeScreen do
    use Dala.Screen, event_delivery: :legacy

    dala do
      pubsub do
        subscribe("chat:room",
          on_message: :handle_chat,
          pubsub: Dala.Spark.PubSubWiringTest.Bus,
          delivery: :envelope
        )
      end

      screen name: :envelope_pubsub do
        column do
          text("envelope")
        end
      end
    end

    def mount(_params, _session, socket), do: {:ok, Dala.Socket.assign(socket, :last, nil)}

    def handle_chat(message, socket) do
      {:noreply, Dala.Socket.assign(socket, :last, message)}
    end
  end

  setup do
    start_supervised!({Dala.PubSub, name: @bus})
    start_supervised!(Dala.Screen.Manager)
    :ok
  end

  defp eventually(fun, attempts \\ 50)

  defp eventually(_fun, 0), do: flunk("condition never became true")

  defp eventually(fun, attempts) do
    if fun.() do
      :ok
    else
      Process.sleep(10)
      eventually(fun, attempts - 1)
    end
  end

  test "raw subscriptions receive raw terms scoped to declared topics and unsubscribe on terminate" do
    {:ok, pid} = Dala.Screen.start_link(RawScreen, %{})

    on_exit(fn ->
      if Process.alive?(pid), do: GenServer.stop(pid, :normal)
    end)

    :ok = Dala.PubSub.broadcast(@bus, "chat:room", {:message, "hello"})
    eventually(fn -> Dala.Screen.get_socket(pid).assigns.last == {:message, "hello"} end)

    :ok = Dala.PubSub.broadcast(@bus, "other:room", :ignored)
    Process.sleep(30)
    assert Dala.Screen.get_socket(pid).assigns.last == {:message, "hello"}

    GenServer.stop(pid, :normal)
    eventually(fn -> Dala.PubSub.subscriber_count(@bus, "chat:room") == 0 end)
  end

  test "envelope subscriptions receive canonical messages only from publish" do
    {:ok, pid} = Dala.Screen.start_link(EnvelopeScreen, %{})

    on_exit(fn ->
      if Process.alive?(pid), do: GenServer.stop(pid, :normal)
    end)

    assert {:ok, %Message{} = msg} = Dala.PubSub.publish(@bus, "chat:room", :message, "hello")
    eventually(fn -> Dala.Screen.get_socket(pid).assigns.last == msg end)

    :ok = Dala.PubSub.broadcast(@bus, "chat:room", :raw_message)
    Process.sleep(30)
    assert Dala.Screen.get_socket(pid).assigns.last == msg

    GenServer.stop(pid, :normal)
    eventually(fn -> Dala.PubSub.subscriber_count(@bus, "chat:room") == 0 end)
  end
end

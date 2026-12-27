defmodule Dala.Platform.PubSubContractTest do
  use ExUnit.Case, async: false

  alias Dala.Message
  alias Dala.Message.Source
  alias Dala.PubSub

  @pubsub Dala.PubSub.ContractTest

  setup do
    start_supervised!({Dala.PubSub, name: @pubsub})
    :ok
  end

  defp start_subscriber(topic, opts, parent) do
    pid =
      spawn(fn ->
        :ok = PubSub.subscribe(@pubsub, topic, opts)
        send(parent, {:ready, self()})

        loop = fn loop ->
          receive do
            :stop ->
              :ok

            msg ->
              send(parent, {:relay, self(), msg})
              loop.(loop)
          end
        end

        loop.(loop)
      end)

    on_exit(fn -> if Process.alive?(pid), do: send(pid, :stop) end)
    assert_receive {:ready, ^pid}, 500
    pid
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

  test "contract publish delivers a canonical envelope to envelope subscribers" do
    :ok = PubSub.subscribe(@pubsub, {:room, 1}, delivery: :envelope)

    assert {:ok, %Message{} = msg} =
             PubSub.publish(@pubsub, {:room, 1}, :updated, %{id: 1},
               source: [kind: :service, id: :notifier]
             )

    assert msg.kind == :pubsub
    assert msg.channel == {:room, 1}
    assert msg.event == :updated
    assert msg.payload == %{id: 1}
    assert %Source{kind: :service, id: :notifier} = msg.source
    assert_received {:dala_message, ^msg}
  end

  test "mixed raw and envelope subscribers on one topic only receive their chosen shape" do
    me = self()
    raw = start_subscriber("mixed", [], me)
    envelope = start_subscriber("mixed", [delivery: :envelope], me)

    :ok = PubSub.broadcast(@pubsub, "mixed", {:hello, "world"})
    assert_receive {:relay, ^raw, {:hello, "world"}}

    assert {:ok, %Message{} = msg} = PubSub.publish(@pubsub, "mixed", :ping, %{n: 1})
    assert_receive {:relay, ^envelope, {:dala_message, ^msg}}

    refute_receive {:relay, ^envelope, {:hello, "world"}}, 50
    refute_receive {:relay, ^raw, {:dala_message, _}}, 50
  end

  test "legacy raw subscribe and broadcast behavior is unchanged" do
    :ok = PubSub.subscribe(@pubsub, "legacy")
    :ok = PubSub.broadcast(@pubsub, "legacy", {:raw, 1})
    assert_received {:raw, 1}

    worker = start_subscriber("legacy_from", [], self())
    :ok = PubSub.broadcast_from(@pubsub, worker, "legacy_from", :excluded)
    refute_received {:relay, ^worker, :excluded}
    :ok = PubSub.broadcast_from(@pubsub, self(), "legacy_from", :included)
    assert_receive {:relay, ^worker, :included}

    :ok = PubSub.unsubscribe(@pubsub, "legacy")
    :ok = PubSub.broadcast(@pubsub, "legacy", :gone)
    refute_received :gone
  end

  test "contract publish supports sender exclusion and unsubscribe" do
    :ok = PubSub.subscribe(@pubsub, {:room, 2}, delivery: :envelope)
    other = start_subscriber({:room, 2}, [delivery: :envelope], self())

    assert {:ok, msg} = PubSub.publish(@pubsub, {:room, 2}, :volume, 10, from: self())
    assert_receive {:relay, ^other, {:dala_message, ^msg}}
    refute_received {:dala_message, ^msg}

    :ok = PubSub.unsubscribe(@pubsub, {:room, 2})
    assert {:ok, _msg} = PubSub.publish(@pubsub, {:room, 2}, :volume, 11)
    assert_receive {:relay, ^other, {:dala_message, _}}
    refute_received {:dala_message, _}
  end

  test "invalid topics, deliveries, and events are rejected without delivery" do
    assert {:error, {:invalid_topic, :pid_not_allowed}} =
             PubSub.subscribe(@pubsub, {:room, self()}, delivery: :envelope)

    assert {:error, :invalid_topic} = PubSub.subscribe(@pubsub, :room, delivery: :envelope)

    assert {:error, {:invalid_delivery, :bogus}} =
             PubSub.subscribe(@pubsub, "t", delivery: :bogus)

    assert {:error, :invalid_topic} = PubSub.publish(@pubsub, :bad, :event)
    assert {:error, :invalid_topic} = PubSub.broadcast(@pubsub, :bad, :term)
    assert {:error, {:invalid_event, "not_an_atom"}} = PubSub.publish(@pubsub, "t", "not_an_atom")
    assert PubSub.subscriber_count(@pubsub, "t") == 0
    refute_received {:dala_message, _}
  end

  test "subscriber counts include typed topics and drop dead subscribers" do
    assert 0 == PubSub.subscriber_count(@pubsub, {:room, 3})

    :ok = PubSub.subscribe(@pubsub, {:room, 3}, delivery: :envelope)
    assert 1 == PubSub.subscriber_count(@pubsub, {:room, 3})

    parent = self()

    pid =
      spawn(fn ->
        :ok = PubSub.subscribe(@pubsub, {:room, 3}, delivery: :envelope)
        send(parent, :subscribed)

        receive do
          :stop -> :ok
        end
      end)

    assert_receive :subscribed, 500
    assert 2 == PubSub.subscriber_count(@pubsub, {:room, 3})

    send(pid, :stop)
    eventually(fn -> PubSub.subscriber_count(@pubsub, {:room, 3}) == 1 end)

    assert {:ok, _msg} = PubSub.publish(@pubsub, {:room, 3}, :tick)
    assert_received {:dala_message, %Message{event: :tick}}
  end

  test "Dala.PubSub facade exposes contract arities" do
    :ok = PubSub.subscribe(@pubsub, {:facade, :topic}, delivery: :envelope)
    assert {:ok, %Message{event: :done}} = PubSub.publish(@pubsub, {:facade, :topic}, :done)
    assert_received {:dala_message, %Message{event: :done}}
  end
end

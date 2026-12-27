defmodule Dala.MessageTest do
  use ExUnit.Case, async: true

  alias Dala.Event
  alias Dala.Event.Address
  alias Dala.Message
  alias Dala.Message.Source

  defp attrs(overrides \\ []) do
    Keyword.merge(
      [
        kind: :dispatch,
        source: [kind: :service, id: MyApp.Worker],
        channel: {:worker, :sync},
        event: :started,
        payload: %{id: 42},
        meta: %{correlation_id: "c-1"}
      ],
      overrides
    )
  end

  defp message(overrides \\ []) do
    {:ok, msg} = Message.new(attrs(overrides))
    msg
  end

  describe "new/1 and envelope representation" do
    test "builds a versioned message and preserves all fields" do
      {:ok, msg} = Message.new(attrs())

      assert msg.version == 1
      assert msg.kind == :dispatch
      assert %Source{kind: :service, id: MyApp.Worker} = msg.source
      assert msg.channel == {:worker, :sync}
      assert msg.event == :started
      assert msg.payload == %{id: 42}
      assert msg.meta == %{correlation_id: "c-1"}
    end

    test "accepts a Source struct and map and wraps into a mailbox envelope" do
      source = %Source{kind: :ui, id: MyScreen}

      {:ok, msg} = Message.new(attrs(source: source))
      assert msg.source == source

      assert {:ok, {:dala_message, ^msg}} = Message.wrap(msg)
      assert Message.envelope?({:dala_message, msg})
      assert {:ok, ^msg} = Message.unwrap({:dala_message, msg})
    end

    test "new!/1 raises on invalid input" do
      assert_raise ArgumentError, ~r/invalid Dala.Message/, fn ->
        Message.new!(kind: :unknown, channel: "t", event: :x, source: [id: :s])
      end
    end

    test "to_map/1 returns a plain map with source map" do
      msg = message()
      map = Message.to_map(msg)

      assert map.version == 1
      assert map.kind == :dispatch
      assert map.source == %{kind: :service, id: MyApp.Worker, pid: nil}
      assert map.channel == {:worker, :sync}
      assert map.event == :started
      assert {:error, :not_a_message} = Message.to_map(:not_a_message)
    end

    test "format/1 renders a readable summary" do
      text = Message.format(message())

      assert text =~ "Dala.Message<dispatch"
      assert text =~ "service:MyApp.Worker"
      assert text =~ "worker:sync#started"
      assert inspect(message()) =~ "Dala.Message<dispatch"
    end
  end

  describe "envelope identification and matching" do
    test "distinguishes valid envelopes from arbitrary terms" do
      msg = message()

      assert Message.envelope?({:dala_message, msg})
      refute Message.envelope?({:dala_message, "not a message"})
      refute Message.envelope?({:other, msg})
      refute Message.envelope?(msg)

      malformed = %{msg | event: nil}
      refute Message.envelope?({:dala_message, malformed})
    end

    test "match?/2 matches message fields and source filters" do
      msg = message()

      assert Message.match?(msg, kind: :dispatch)
      assert Message.match?({:dala_message, msg}, channel: {:worker, :sync}, event: :started)
      assert Message.match?(msg, source: [kind: :service])
      assert Message.match?(msg, source: %{id: MyApp.Worker})
      refute Message.match?(msg, kind: :pubsub)
      refute Message.match?(msg, event: :stopped)
      refute Message.match?({:not_a_message, msg}, kind: :dispatch)
      refute Message.match?(:nope, kind: :dispatch)
    end
  end

  describe "validation" do
    test "rejects missing or malformed required fields" do
      assert {:error, :missing_source} = Message.new(Keyword.delete(attrs(), :source))
      assert {:error, :invalid_source} = Message.new(attrs(source: "worker"))
      assert {:error, {:invalid_kind, nil}} = Message.new(Keyword.delete(attrs(), :kind))
      assert {:error, {:invalid_kind, :bogus}} = Message.new(attrs(kind: :bogus))
      assert {:error, {:invalid_event, nil}} = Message.new(Keyword.delete(attrs(), :event))
      assert {:error, {:invalid_event, "started"}} = Message.new(attrs(event: "started"))
      assert {:error, :invalid_topic} = Message.new(Keyword.delete(attrs(), :channel))
      assert {:error, {:invalid_meta, []}} = Message.new(attrs(meta: []))
      assert {:error, {:unsupported_version, 2}} = Message.new(attrs(version: 2))
    end

    test "rejects invalid source kinds, ids, and pids" do
      assert {:error, {:invalid_source, {:invalid_source_kind, :bogus}}} =
               Message.new(attrs(source: [kind: :bogus, id: :worker]))

      assert {:error, {:invalid_source, {:invalid_source_id, :pid_not_allowed}}} =
               Message.new(attrs(source: [kind: :service, id: self()]))

      assert {:error, {:invalid_source, :invalid_source_pid}} =
               Message.new(attrs(source: [kind: :service, id: :worker, pid: :not_a_pid]))
    end

    test "wrap/1 rejects malformed messages without producing an envelope" do
      malformed = %{message() | event: nil}

      assert {:error, {:invalid_event, nil}} = Message.wrap(malformed)
      assert {:error, :invalid_message} = Message.wrap(:not_a_message)
      assert {:error, :not_a_message} = Message.unwrap(:not_a_message)
    end

    test "never creates atoms from runtime strings" do
      new_atom = "dala_message_test_#{System.unique_integer([:positive])}"

      assert {:ok, msg} =
               Message.new(
                 attrs(
                   event: :started,
                   source: [kind: :service, id: new_atom],
                   channel: {:worker, new_atom}
                 )
               )

      assert msg.source.id == new_atom
      assert {:error, :not_an_event} = Message.from_event({:tap, new_atom})
      assert {:error, {:invalid_kind, nil}} = Message.new(attrs(kind: nil))
      assert_raise ArgumentError, fn -> String.to_existing_atom(new_atom) end
    end
  end

  describe "typed topic validation" do
    test "accepts legacy binaries and typed topic tuples" do
      assert :ok = Message.validate_topic("chat:room:1")
      assert :ok = Message.validate_topic({:room, 42})
      assert :ok = Message.validate_topic({:room, "abc"})
      assert {:ok, {:room, "abc"}} = Message.topic(:room, "abc")
    end

    test "rejects malformed typed topics" do
      assert {:error, :invalid_topic} = Message.validate_topic(:room)
      assert {:error, :invalid_topic} = Message.validate_topic({"room", 42})

      assert {:error, {:invalid_topic, :pid_not_allowed}} =
               Message.validate_topic({:room, self()})

      assert {:error, {:invalid_topic, :nil_not_allowed}} = Message.validate_topic({:room, nil})
      assert {:error, {:invalid_topic, :pid_not_allowed}} = Message.topic(:room, self())
    end
  end

  describe "UI event interop" do
    test "converts canonical UI event envelopes losslessly" do
      address =
        Address.new(
          screen: MyScreen,
          widget: :button,
          id: :save,
          component_path: [:form],
          render_id: 7
        )

      event = {:dala_event, address, :tap, %{x: 1}}

      assert {:ok, msg} = Message.from_event(event)
      assert msg.kind == :ui_event
      assert msg.event == :tap
      assert msg.payload == %{x: 1}
      assert msg.meta.address == address
      assert msg.channel == {:ui, :button}
      assert {:ok, ^event} = Message.to_event(msg)
      assert {:ok, ^event} = Message.to_event({:dala_message, msg})
    end

    test "supports source, channel, and meta overrides" do
      address = Address.new(screen: MyScreen, widget: :button, id: :save)
      event = {:dala_event, address, :tap, nil}

      assert {:ok, msg} =
               Message.from_event(event,
                 source: [kind: :ui, id: :custom],
                 channel: {:ui, :custom_channel},
                 meta: %{trace_id: "t-1"}
               )

      assert msg.source.id == :custom
      assert msg.channel == {:ui, :custom_channel}
      assert msg.meta.trace_id == "t-1"
      assert msg.meta.address == address
    end

    test "does not misclassify non-event terms" do
      assert {:error, :not_an_event} = Message.from_event({:tap, :save})
      assert {:error, :not_an_event} = Message.from_event({:dala_event, %{}, :tap, nil})
      assert {:error, :not_an_event} = Message.from_event(:not_an_event)
      assert {:error, :not_a_ui_message} = Message.to_event(message())
      assert {:error, :missing_ui_address} = Message.to_event(%{message() | kind: :ui_event})
    end

    test "leaves Dala.Event.dispatch/4 behavior unchanged" do
      address = Address.new(screen: MyScreen, widget: :button, id: :save)

      assert :ok = Event.dispatch(self(), address, :tap, %{x: 1})
      assert_received {:dala_event, ^address, :tap, %{x: 1}}
      assert Event.is_event?({:dala_event, address, :tap, %{x: 1}})
    end
  end
end

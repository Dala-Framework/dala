defmodule Dala.Spark.Transformers.Pubsub do
  @moduledoc """
  Spark transformer that wires declarative PubSub subscriptions from the DSL.

  Generates lifecycle hooks (`__dala_pubsub_subscribe__/0` and
  `__dala_pubsub_unsubscribe__/0`) and a scoped message router
  (`__dala_pubsub_handle__/2`). The screen server calls the hooks during
  mount/terminate and routes incoming scoped PubSub messages through the
  router, without forwarding unrelated messages.

  By default subscriptions use raw delivery (so handlers receive the original
  message shape); `delivery: :envelope` opts into canonical `%Dala.Message{}`
  delivery from `Dala.PubSub.publish/4-5`.
  """

  use Spark.Dsl.Transformer

  @impl true
  def transform(dsl_state) do
    subscriptions = Spark.Dsl.Transformer.get_entities(dsl_state, [:pubsub])

    case subscriptions do
      [] ->
        {:ok, dsl_state}

      subs ->
        subscriptions =
          Enum.map(subs, fn sub ->
            {Map.get(sub, :pubsub) || Dala.PubSub, Map.get(sub, :topic),
             Map.get(sub, :on_message), Map.get(sub, :delivery) || :raw}
          end)

        code = build_code(subscriptions)
        {:ok, Spark.Dsl.Transformer.eval(dsl_state, [], code)}
    end
  end

  defp build_code(subscriptions) do
    subscribe_pairs =
      Enum.map(subscriptions, fn {pubsub, topic, _handler, delivery} ->
        mode = if delivery == :envelope, do: :envelope, else: :scoped
        {pubsub, topic, mode}
      end)

    unsubscribe_pairs =
      Enum.map(subscriptions, fn {pubsub, topic, _handler, _delivery} ->
        {pubsub, topic}
      end)

    route_clauses =
      Enum.map(subscriptions, fn {_pubsub, topic, handler, delivery} ->
        route_clause(topic, handler, delivery)
      end)

    quote do
      def __dala_pubsub_subscribe__ do
        Enum.each(unquote(Macro.escape(subscribe_pairs)), fn {pubsub, topic, mode} ->
          if Process.whereis(pubsub) do
            Dala.Platform.PubSub.subscribe(pubsub, topic, delivery: mode)
          end
        end)

        :ok
      end

      def __dala_pubsub_unsubscribe__ do
        Enum.each(unquote(Macro.escape(unsubscribe_pairs)), fn {pubsub, topic} ->
          if Process.whereis(pubsub) do
            Dala.Platform.PubSub.unsubscribe(pubsub, topic)
          end
        end)

        :ok
      end

      unquote_splicing(route_clauses)

      def __dala_pubsub_handle__(_message, _socket), do: :passthrough
    end
  end

  defp route_clause(topic, handler, :envelope) do
    quote do
      def __dala_pubsub_handle__(
            {:dala_message, %Dala.Message{channel: unquote(Macro.escape(topic))} = message},
            socket
          ) do
        {:handled, apply(__MODULE__, unquote(handler), [message, socket])}
      end
    end
  end

  defp route_clause(topic, handler, _raw) do
    quote do
      def __dala_pubsub_handle__({:dala_pubsub, unquote(Macro.escape(topic)), message}, socket) do
        {:handled, apply(__MODULE__, unquote(handler), [message, socket])}
      end
    end
  end
end

defmodule Dala.Platform.PubSub do
  @moduledoc """
  Simplified PubSub for Dala apps using Elixir's built-in Registry.

  No Redis, no adapters — just fast local pubsub for screens to communicate.

  ## Usage

      # In your app's supervision tree:
      children = [
        {Dala.PubSub, name: MyApp.PubSub}
      ]

      # Subscribe to topics:
      Dala.PubSub.subscribe(MyApp.PubSub, "user:123")

      # Broadcast raw messages (legacy path):
      Dala.PubSub.broadcast(MyApp.PubSub, "user:123", {:update, %{id: 123}})

  ## Contract messages

  Typed topics (`{namespace, key}`) and contract-aware delivery are opt-in:

      # Subscribe for canonical %Dala.Message{} envelopes:
      Dala.PubSub.subscribe(MyApp.PubSub, {:user, 123}, delivery: :envelope)

      # Publish a canonical envelope:
      {:ok, msg} =
        Dala.PubSub.publish(MyApp.PubSub, {:user, 123}, :updated, %{id: 123})

  Legacy `subscribe/2` and `broadcast/3` continue to deliver raw terms to raw
  subscribers. Contract subscribers receive `{:dala_message, %Dala.Message{}}`
  only from `publish/4-5`; raw broadcasts only reach raw subscribers.
  """

  alias Dala.Message

  @type t :: atom
  @type topic :: binary | {atom, term}
  @type message :: term
  @type delivery :: :raw | :envelope | :scoped

  @doc """
  Returns a child specification for pubsub with the given `options`.

  Required option:
    * `:name` - the name of the pubsub instance
  """
  @spec child_spec(keyword) :: Supervisor.child_spec()
  def child_spec(options) do
    name = Keyword.fetch!(options, :name)

    %{
      id: name,
      start: {__MODULE__, :start_link, [options]},
      type: :supervisor
    }
  end

  @doc """
  Starts a PubSub instance.

  ## Options

    * `:name` - the name of the pubsub instance (required)
  """
  @spec start_link(keyword) :: {:ok, pid} | {:error, term}
  def start_link(options) do
    name = Keyword.fetch!(options, :name)

    children = [
      {Registry, keys: :duplicate, name: name, partitions: System.schedulers_online()}
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: supervisor_name(name))
  end

  @doc """
  Subscribes the caller to a topic with raw delivery.

      Dala.PubSub.subscribe(MyApp.PubSub, "user:123")
  """
  @spec subscribe(t, topic) :: :ok | {:error, term}
  def subscribe(pubsub, topic), do: subscribe(pubsub, topic, [])

  @doc """
  Subscribes the caller to a topic.

  ## Options

    * `:delivery` - `:raw` (default) delivers raw terms from `broadcast/3`,
      `:envelope` delivers `{:dala_message, %Dala.Message{}}` from
      `publish/4-5`, and `:scoped` is used by framework-generated DSL
      subscriptions to wrap raw terms with their topic.
  """
  @spec subscribe(t, topic, keyword()) :: :ok | {:error, term}
  def subscribe(pubsub, topic, opts) when is_list(opts) do
    with :ok <- Message.validate_topic(topic),
         {:ok, delivery} <- validate_delivery(Keyword.get(opts, :delivery, :raw)) do
      register(pubsub, topic, delivery)
    end
  end

  @doc """
  Unsubscribes the caller from a topic.

      Dala.PubSub.unsubscribe(MyApp.PubSub, "user:123")
  """
  @spec unsubscribe(t, topic) :: :ok | {:error, term}
  def unsubscribe(pubsub, topic) do
    with :ok <- Message.validate_topic(topic) do
      Registry.unregister(pubsub, topic)
    end
  end

  @doc """
  Broadcasts a raw message to raw subscribers of a topic.

      Dala.PubSub.broadcast(MyApp.PubSub, "user:123", {:update, data})
  """
  @spec broadcast(t, topic, message) :: :ok | {:error, term}
  def broadcast(pubsub, topic, message) do
    with :ok <- Message.validate_topic(topic) do
      dispatch_raw(pubsub, topic, message, nil)
    end
  end

  @doc """
  Broadcasts a raw message to all raw subscribers except the sender.

      Dala.PubSub.broadcast_from(MyApp.PubSub, self(), "user:123", {:update, data})
  """
  @spec broadcast_from(t, pid, topic, message) :: :ok | {:error, term}
  def broadcast_from(pubsub, from, topic, message) when is_pid(from) do
    with :ok <- Message.validate_topic(topic) do
      dispatch_raw(pubsub, topic, message, from)
    end
  end

  @doc """
  Publishes a canonical message envelope to envelope subscribers of a topic.

  Options:
    * `:source` / `:source_id` - override the message source (defaults to
      `%Dala.Message.Source{kind: :service, id: :pubsub, pid: self()}`)
    * `:meta` - map of metadata
    * `:from` - pid to exclude from delivery

  Returns `{:ok, message}` or `{:error, reason}`.
  """
  @spec publish(t, topic, atom, term, keyword()) ::
          {:ok, Message.t()} | {:error, term()}
  def publish(pubsub, topic, event, payload \\ nil, opts \\ [])

  def publish(pubsub, topic, event, payload, opts) when is_list(opts) do
    with :ok <- Message.validate_topic(topic),
         {:ok, message} <- build_message(topic, event, payload, opts) do
      deliver_envelope(pubsub, topic, message, Keyword.get(opts, :from))
      Dala.Message.Trace.broadcast(message)
      {:ok, message}
    end
  end

  @doc """
  Returns all topics subscribed by the calling process.
  """
  @spec topics(t) :: [topic]
  def topics(pubsub) do
    Registry.keys(pubsub, self()) |> Enum.uniq()
  end

  @doc """
  Returns the number of subscribers for a topic.
  """
  @spec subscriber_count(t, topic) :: non_neg_integer
  def subscriber_count(pubsub, topic) do
    Registry.lookup(pubsub, topic) |> length()
  end

  defp register(pubsub, topic, delivery) do
    case Registry.register(pubsub, topic, delivery) do
      {:ok, _} -> :ok
      {:error, _} = error -> error
    end
  rescue
    ArgumentError -> {:error, :pubsub_not_started}
  catch
    :exit, _ -> {:error, :pubsub_not_started}
  end

  defp validate_delivery(delivery) when delivery in [:raw, :envelope, :scoped],
    do: {:ok, delivery}

  defp validate_delivery(other), do: {:error, {:invalid_delivery, other}}

  defp dispatch_raw(pubsub, topic, message, from) do
    Registry.dispatch(pubsub, topic, fn entries ->
      for {pid, mode} <- entries, pid != from do
        case normalize_mode(mode) do
          :raw -> send(pid, message)
          :scoped -> send(pid, {:dala_pubsub, topic, message})
          :envelope -> :ok
        end
      end
    end)

    :ok
  end

  defp build_message(topic, event, payload, opts) do
    source =
      Keyword.get(opts, :source) ||
        %Message.Source{
          kind: :service,
          id: Keyword.get(opts, :source_id, :pubsub),
          pid: self()
        }

    Message.new(
      kind: :pubsub,
      source: source,
      channel: topic,
      event: event,
      payload: payload,
      meta: Keyword.get(opts, :meta, %{})
    )
  end

  defp deliver_envelope(pubsub, topic, message, from) do
    Registry.dispatch(pubsub, topic, fn entries ->
      for {pid, mode} <- entries,
          pid != from,
          normalize_mode(mode) == :envelope do
        send(pid, {:dala_message, message})
      end
    end)

    :ok
  end

  defp normalize_mode(nil), do: :raw
  defp normalize_mode(mode) when mode in [:raw, :envelope, :scoped], do: mode
  defp normalize_mode(_), do: :raw

  defp supervisor_name(name) when is_atom(name) do
    Module.concat(name, Supervisor)
  end
end

defmodule Dala.Message.Trace do
  @moduledoc """
  Opt-in tracing of `Dala.Message` contract traffic for debugging.

  Subscribers receive `{:dala_message_trace, %Dala.Message{}}` whenever a
  message is published through PubSub, dispatched through the message contract
  or screen manager, or classified at the native/device ingress boundary.

  Tracing is disabled by default: the ETS table is created lazily on
  `start/0` or `subscribe/1`, and `broadcast/1` performs a single
  `:ets.whereis/1` check when disabled, adding no trace messages or subscriber
  buffer allocations.

  ## Usage

      Dala.Message.Trace.start()
      Dala.Message.Trace.subscribe()
      Dala.Message.Trace.subscribe(fn msg -> msg.channel == {:platform, :camera} end)
      Dala.Message.Trace.subscribe(channel: {:device, :lifecycle})

  Messages arrive in the tracer mailbox as `{:dala_message_trace, message}`.
  Use `capture/1`, `drain/1`, and `stop_capture/1` for a bounded collector.
  """

  alias Dala.Message

  @table :dala_message_trace

  @doc "Start the tracing table. Idempotent."
  @spec start() :: :ok
  def start do
    case :ets.whereis(@table) do
      :undefined ->
        :ets.new(@table, [:named_table, :set, :public, read_concurrency: true])
        :ok

      _ ->
        :ok
    end
  end

  @doc "True when the tracing table is active."
  @spec enabled?() :: boolean()
  def enabled?, do: :ets.whereis(@table) != :undefined

  @doc "Stop tracing and tear down the table."
  @spec stop() :: :ok
  def stop do
    case :ets.whereis(@table) do
      :undefined -> :ok
      _ -> :ets.delete(@table)
    end

    :ok
  end

  @doc """
  Subscribe the current process to trace messages.

  `filter` may be a 1-arity function `(Dala.Message.t() -> boolean())`, a
  keyword list accepted by `Dala.Message.match?/2`, or `nil` for all messages.
  """
  @spec subscribe((Message.t() -> boolean()) | keyword() | nil) :: :ok
  def subscribe(filter \\ nil) do
    start()
    :ets.insert(@table, {self(), filter})
    :ok
  end

  @doc "Unsubscribe the current process."
  @spec unsubscribe() :: :ok
  def unsubscribe do
    case :ets.whereis(@table) do
      :undefined -> :ok
      _ -> :ets.delete(@table, self())
    end

    :ok
  end

  @doc """
  Broadcast a traced message to subscribers. Internal API.

  Zero-cost when tracing is disabled (table not created).
  """
  @spec broadcast(Message.t()) :: :ok
  def broadcast(%Message{} = message) do
    case :ets.whereis(@table) do
      :undefined ->
        :ok

      _ ->
        :ets.foldl(
          fn {pid, filter}, _acc ->
            if Process.alive?(pid) do
              if matches?(filter, message) do
                send(pid, {:dala_message_trace, message})
              end
            else
              :ets.delete(@table, pid)
            end

            :ok
          end,
          :ok,
          @table
        )

        :ok
    end
  end

  @doc "Start an opt-in trace collector process storing recent messages."
  @spec capture(keyword()) :: pid()
  def capture(opts \\ []) do
    filter = Keyword.get(opts, :filter)
    limit = Keyword.get(opts, :limit, 200)
    parent = self()

    pid =
      spawn_link(fn ->
        start()
        subscribe(filter)
        send(parent, {:message_trace_capture_ready, self()})
        capture_loop([], limit)
      end)

    receive do
      {:message_trace_capture_ready, ^pid} -> pid
    after
      1000 -> pid
    end
  end

  @doc "Return captured trace messages and clear the collector buffer."
  @spec drain(pid()) :: [Message.t()]
  def drain(pid) when is_pid(pid) do
    ref = make_ref()
    send(pid, {:drain, self(), ref})

    receive do
      {:drained, ^ref, messages} -> messages
    after
      1000 -> []
    end
  end

  @doc "Stop a collector started by `capture/1`."
  @spec stop_capture(pid()) :: :ok
  def stop_capture(pid) when is_pid(pid) do
    if Process.alive?(pid), do: send(pid, :stop)
    :ok
  end

  defp matches?(nil, _message), do: true

  defp matches?(filter, message) when is_function(filter, 1) do
    try do
      !!filter.(message)
    rescue
      _ -> false
    end
  end

  defp matches?(filters, message) when is_list(filters) do
    Message.match?(message, filters)
  end

  defp capture_loop(messages, limit) do
    receive do
      {:dala_message_trace, message} ->
        capture_loop(Enum.take([message | messages], limit), limit)

      {:drain, from, ref} ->
        send(from, {:drained, ref, Enum.reverse(messages)})
        capture_loop([], limit)

      :stop ->
        unsubscribe()
        :ok
    end
  end
end

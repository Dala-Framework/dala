defmodule Dala.Component do
  @moduledoc """
  Public API for native view components.

  This module delegates tree expansion to `Dala.Ui.NativeView` and exposes
  messaging helpers for screen↔component communication using the canonical
  `%Dala.Message{}` contract.

  Components receive a `Dala.Socket` carrying owner screen pid and component
  id (`Dala.Socket.screen_pid/1` and `Dala.Socket.component_id/1`). Use
  `emit/3-4` from component code to message the owner screen (or another
  valid target), and `send_message/4-5` from a screen to message an active
  component by id.
  """

  alias Dala.Ui.NativeView

  @doc """
  Walk a node tree, expanding `:native_view` nodes into serialisable form.
  """
  @spec expand(map(), pid(), atom()) :: {map(), MapSet.t()}
  defdelegate expand(tree, screen_pid, platform), to: NativeView

  @doc """
  Look up an active component pid on a screen by component id.

  Returns `{:ok, pid}`, `{:error, :not_found}`, or `{:error, :dead_target}`
  when a stale registration was found and cleaned up.
  """
  @spec lookup(pid(), atom()) :: {:ok, pid()} | {:error, :not_found | :dead_target}
  def lookup(screen_pid, component_id) do
    Dala.ComponentRegistry.lookup_by_id(screen_pid, component_id)
  end

  @doc """
  Emit a validated `:dispatch` message from a component socket.

  The socket must carry owner screen pid and component id context (mounted
  component sockets do). The default target is the owner screen pid; override
  it with `:target` (any `Dala.Message` target form, including
  `{:screen, identifier}`). The default source is
  `%Dala.Message.Source{kind: :ui, id: component_id, pid: self()}` and the
  default channel is `{:component, component_id}`.

  Options:

    * `:target` - dispatch target (default: owner screen pid)
    * `:channel` - typed topic or binary topic
    * `:source` / `:source_id` / `:source_kind` - override the component source
    * `:meta` - metadata map
    * `:reply_to` / `:correlation_id` - metadata conveniences

  Returns `:ok` or `{:error, reason}`. Missing socket context returns
  `{:error, :missing_component_context}`; invalid messages or targets are not
  delivered and produce no trace entry.
  """
  @spec emit(Dala.Socket.t(), atom(), term(), keyword()) :: :ok | {:error, term()}
  def emit(socket, event, payload \\ nil, opts \\ [])

  def emit(socket, event, payload, opts) when is_list(opts) do
    with {:ok, screen_pid, component_id} <- component_context(socket),
         {:ok, message} <-
           build_message(
             event,
             payload,
             opts,
             component_source(opts, component_id),
             Keyword.get(opts, :channel) || {:component, component_id}
           ) do
      Dala.Message.dispatch(Keyword.get(opts, :target, screen_pid), message)
    end
  end

  def emit(_socket, _event, _payload, _opts), do: {:error, :invalid_options}

  @doc """
  Send a validated `:dispatch` message to an active component by id.

  `screen_pid` is the owner screen process and `component_id` is the component
  id registered on that screen. The default channel is
  `{:component, component_id}` and the default source is the caller's identity
  (a registered screen becomes a `:ui` source, other processes a `:service`
  source; override with `:source`/`:source_id`/`:source_kind`).

  Options also include `:channel`, `:meta`, `:reply_to`, and
  `:correlation_id`. Returns `:ok`, `{:error, :not_found}` for unknown
  components, `{:error, :dead_target}` for stale component registrations, or
  a validation error. Failures never deliver or trace.
  """
  @spec send_message(pid(), atom(), atom(), term(), keyword()) :: :ok | {:error, term()}
  def send_message(screen_pid, component_id, event, payload \\ nil, opts \\ [])

  def send_message(screen_pid, component_id, event, payload, opts) when is_list(opts) do
    with {:ok, component_pid} <-
           Dala.ComponentRegistry.lookup_by_id(screen_pid, component_id),
         {:ok, message} <-
           build_message(
             event,
             payload,
             opts,
             Dala.Message.source_from_opts(opts),
             Keyword.get(opts, :channel) || {:component, component_id}
           ) do
      Dala.Message.dispatch(component_pid, message)
    end
  end

  def send_message(_screen_pid, _component_id, _event, _payload, _opts),
    do: {:error, :invalid_options}

  defp component_context(%Dala.Socket{} = socket) do
    screen_pid = Dala.Socket.screen_pid(socket)
    component_id = Dala.Socket.component_id(socket)

    if is_pid(screen_pid) and not is_nil(component_id) do
      {:ok, screen_pid, component_id}
    else
      {:error, :missing_component_context}
    end
  end

  defp component_context(_), do: {:error, :missing_component_context}

  defp component_source(opts, component_id) do
    cond do
      not is_nil(Keyword.get(opts, :source)) ->
        Keyword.get(opts, :source)

      Keyword.has_key?(opts, :source_id) ->
        Dala.Message.source_from_opts(opts)

      true ->
        %Dala.Message.Source{kind: :ui, id: component_id, pid: self()}
    end
  end

  defp build_message(event, payload, opts, source, channel) do
    Dala.Message.new(
      kind: :dispatch,
      source: source,
      channel: channel,
      event: event,
      payload: payload,
      meta: Dala.Message.build_meta(opts)
    )
  end
end

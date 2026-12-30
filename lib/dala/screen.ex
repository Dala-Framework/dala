defmodule Dala.Screen do
  @moduledoc """
  Behaviour and macros for Dala screens.

  This module delegates to `Dala.Screen.Screen` for screen functionality.
  """

  @doc """
  Optional callback for canonical contract messages.

  When a screen implements `handle_message/2`, canonical
  `{:dala_message, %Dala.Message{}}` envelopes are delivered to this callback
  (with the unwrapped `%Dala.Message{}` struct) instead of `handle_info/2`.
  Screens that do not implement it keep existing `handle_info/2` delivery.
  """
  @callback handle_message(Dala.Message.t(), Dala.Socket.t()) ::
              {:noreply, Dala.Socket.t()} | {:reply, term(), Dala.Socket.t()}

  @optional_callbacks handle_message: 2

  @doc """
  Defines a screen module.

  Options:
    * `:message_delivery` - `:legacy` (default) delivers native/device
      messages as legacy tuples; `:envelope` opts into canonical
      `{:dala_message, %Dala.Message{}}` delivery.
  """
  defmacro __using__(opts) do
    quote do
      use Dala.Screen.Screen, unquote(opts)
    end
  end

  @doc """
  Start a screen process linked to the calling process.

  `params` is passed as the first argument to `mount/3`.
  """
  @spec start_link(module(), map(), keyword()) :: GenServer.on_start()
  defdelegate start_link(screen_module, params, opts \\ []), to: Dala.Screen.Screen

  @doc """
  Start a screen as the root UI screen. Calls mount, renders the component tree
  via `Dala.Renderer`, and calls `set_root_binary` on the resulting view.

  This is the main entry point for production use. `start_link/3` is for tests
  (no NIF calls).
  """
  @spec start_root(module(), map(), keyword()) :: GenServer.on_start()
  defdelegate start_root(screen_module, params \\ %{}, opts \\ []), to: Dala.Screen.Screen

  @doc """
  Dispatch a UI event to the screen process. Returns `:ok` synchronously once
  the event has been processed and the state updated.
  """
  @spec dispatch(pid(), String.t(), map()) :: :ok
  defdelegate dispatch(pid, event, params), to: Dala.Screen.Screen

  @doc """
  Send a raw term or canonical message to a screen via the screen manager.

  `identifier` may be a screen pid, id, or registered name. Raw terms are
  delivered unchanged; `%Dala.Message{}` structs and envelopes are validated
  and delivered as `{:dala_message, message}`.
  """
  @spec dispatch(pid() | atom() | integer(), term()) :: :ok | {:error, term()}
  defdelegate dispatch(identifier, message), to: Dala.Screen.Screen

  @doc """
  Build and send a validated `:dispatch` contract message to a screen.

  The message source defaults to the calling screen's identity when called
  from a screen process. Options:

    * `:source` / `:source_id` / `:source_kind` - override the source identity
    * `:channel` - topic (default `{:screen, :dispatch}`)
    * `:meta` - metadata map
    * `:reply_to` / `:correlation_id` - metadata conveniences

  Returns `:ok`, a validation error, or a screen lookup error
  (`:not_found` / `:dead_target`). Invalid messages are not delivered.
  """
  @spec send_message(pid() | atom() | integer(), atom(), term(), keyword()) ::
          :ok | {:error, term()}
  def send_message(identifier, event, payload \\ nil, opts \\ [])

  def send_message(identifier, event, payload, opts) when is_list(opts) do
    with {:ok, message} <-
           Dala.Message.new(
             kind: :dispatch,
             source: Dala.Message.source_from_opts(opts),
             channel: Keyword.get(opts, :channel) || {:screen, :dispatch},
             event: event,
             payload: payload,
             meta: Dala.Message.build_meta(opts)
           ) do
      Dala.Screen.Manager.dispatch(identifier, message)
    end
  end

  def send_message(_identifier, _event, _payload, _opts), do: {:error, :invalid_options}

  @doc """
  Return the current socket state of a running screen.
  Intended for testing and debugging — not for production app logic.
  """
  @spec get_socket(pid()) :: any()
  defdelegate get_socket(pid), to: Dala.Screen.Screen

  @doc """
  Return the module of the currently active screen in the navigation stack.
  Intended for testing and debugging.
  """
  @spec get_current_module(pid()) :: module()
  defdelegate get_current_module(pid), to: Dala.Screen.Screen

  @doc """
  Return the navigation history (list of `{module, socket}` pairs, head = most recent).
  Intended for testing and debugging.
  """
  @spec get_nav_history(pid()) :: [{module(), Dala.Socket.t()}]
  defdelegate get_nav_history(pid), to: Dala.Screen.Screen

  @doc """
  List all registered screens.

  Returns a list of maps with `:id`, `:name`, `:pid`, `:module`.
  """
  @spec list() :: [%{id: integer, name: atom | nil, pid: pid, module: module}]
  defdelegate list(), to: Dala.Screen.Screen
end

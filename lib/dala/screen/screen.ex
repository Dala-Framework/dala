defmodule Dala.Screen.Screen do
  require Logger
  @compile {:nowarn_undefined, [:Nx]}
  @moduledoc """
  Screen behaviour and Spark DSL entry point.

  ## Usage

      defmodule MyApp.CounterScreen do
        use Dala.Screen

        attribute :count, :integer, default: 0

        screen name: :counter do
          column gap: :space_sm do
            text "Count: @count"
            button "Increment", on_tap: :increment
          end
        end

        def handle_event(:increment, _params, socket) do
          {:noreply, Dala.Socket.assign(socket, :count, socket.assigns.count + 1)}
        end
      end

  ## Starting a screen

      Dala.Screen.start_root(MyApp.CounterScreen, %{})

  ## Dispatching events

    Dala.Screen.dispatch(pid, "increment", %{})
  """

  # Set up Spark DSL - use Dala.Spark.Dsl which registers itself as an extension

  # The __using__ macro now just needs to call `use Dala.Screen`
  defmacro __using__(opts) do
    delivery = Keyword.get(opts, :message_delivery, :legacy)
    event_delivery = Keyword.get(opts, :event_delivery, :canonical)

    unless delivery in [:legacy, :envelope] do
      raise ArgumentError,
            "invalid :message_delivery option #{inspect(delivery)}; expected :legacy or :envelope"
    end

    unless event_delivery in [:canonical, :legacy] do
      raise ArgumentError,
            "invalid :event_delivery option #{inspect(event_delivery)}; expected :canonical or :legacy"
    end

    quote do
      use Dala.Spark.Dsl
      require Dala.Spark.Dsl
      import Dala.Spark.Dsl
      @behaviour Dala.Screen

      @doc false
      def __dala_message_delivery__, do: unquote(delivery)

      @doc false
      def __dala_event_delivery__, do: unquote(event_delivery)

      # Default handle_info implementation
      def handle_info(message, socket) do
        if function_exported?(__MODULE__, :__dala_pubsub_handle__, 2) do
          case apply(__MODULE__, :__dala_pubsub_handle__, [message, socket]) do
            {:handled, reply} -> reply
            :passthrough -> {:noreply, socket}
          end
        else
          {:noreply, socket}
        end
      end

      def terminate(_reason, _socket), do: :ok

      def handle_event(event, _params, _socket) do
        raise "unhandled event #{inspect(event)} in #{inspect(__MODULE__)}. " <>
                "Add a handle_event/3 clause to handle it."
      end

      def handle_event(%Dala.Event.Address{} = address, event, _payload, _socket) do
        raise "unhandled event #{inspect(event)} for #{Dala.Event.Address.to_string(address)} in #{inspect(__MODULE__)}. " <>
                "Add a handle_event/4 clause or opt into `use Dala.Screen, event_delivery: :legacy`."
      end

      defoverridable handle_info: 2, terminate: 2, handle_event: 3, handle_event: 4
    end
  end

  # ── GenServer wrapper ─────────────────────────────────────────────────────

  use GenServer

  @doc """
  Start a screen process linked to the calling process.

  `params` is passed as the first argument to `mount/3`.
  """
  @spec start_link(module(), map(), keyword()) :: GenServer.on_start()
  def start_link(screen_module, params, opts \\ []) do
    {dala_opts, gen_opts} = Keyword.split(opts, [:platform, :nif])
    platform = Keyword.get(dala_opts, :platform, :android)
    nif = Keyword.get(dala_opts, :nif, Dala.Platform.Native)

    GenServer.start_link(
      __MODULE__,
      {screen_module, params, :no_render, platform, nif},
      gen_opts
    )
  end

  @doc """
  Return the module of the currently active screen in the navigation stack.
  Intended for testing and debugging.
  """
  @spec get_current_module(pid()) :: module()
  def get_current_module(pid) do
    GenServer.call(pid, :get_current_module)
  end

  @doc """
  Return the navigation history (list of `{module, socket}` pairs, head = most recent).
  Intended for testing and debugging.
  """
  @spec get_nav_history(pid()) :: [{module(), Dala.Socket.t()}]
  def get_nav_history(pid) do
    GenServer.call(pid, :get_nav_history)
  end

  @doc """
  Send a message to a screen identified by `identifier` (id, name, or pid).

  Returns `:ok` if sent, `{:error, :not_found}` if identifier doesn't match any screen.

  ## Examples

      MyApp.MyScreen.dispatch(:my_screen, {:update, data})
      MyApp.MyScreen.dispatch(123, {:update, data})
      MyApp.MyScreen.dispatch(pid, {:update, data})
  """
  @spec dispatch(identifier :: pid | atom | integer, message :: term) :: :ok | {:error, term}
  def dispatch(identifier, message) do
    Dala.Screen.Manager.dispatch(identifier, message)
  end

  @doc """
  List all registered screens.

  Returns a list of maps with `:id`, `:name`, `:pid`, `:module`.
  """
  @spec list() :: [%{id: integer, name: atom | nil, pid: pid, module: module}]
  def list do
    Dala.Screen.Manager.list()
  end

  # ── Navigation ────────────────────────────────────────────────────────────
  @doc """
  Start a screen as the root UI screen. Calls mount, renders the component tree
  via `Dala.Renderer`, and sends the binary tree to the native side.

  This is the main entry point for production use. `start_link/3` is for tests
  (no NIF calls).
  """
  @spec start_root(module(), map(), keyword()) :: GenServer.on_start()
  def start_root(screen_module, params \\ %{}, opts \\ []) do
    {dala_opts, gen_opts} = Keyword.split(opts, [:platform, :nif])
    platform = Keyword.get(dala_opts, :platform) || Dala.Platform.Native.platform()
    nif = Keyword.get(dala_opts, :nif, Dala.Platform.Native)

    GenServer.start_link(
      __MODULE__,
      {screen_module, params, :render, platform, nif},
      gen_opts
    )
  end

  @doc """
  Dispatch a UI event to the screen process. Returns `:ok` synchronously once
  the event has been processed and the state updated.
  """
  @spec dispatch(pid(), String.t(), map()) :: :ok
  def dispatch(pid, event, params) do
    GenServer.call(pid, {:event, event, params})
  end

  @doc """
  Inject a canonical UI event into a running screen process.

  Used by `Dala.Test` helpers to simulate native interactions through the same
  canonical envelope path used in production. Resolves the active screen when
  `identifier` is `:dala_screen`/an atom, a pid, or a screen id via the manager.
  """
  @spec inject_event(pid() | atom(), atom(), term(), atom(), term()) :: :ok
  def inject_event(identifier, widget, id, event, payload \\ nil) do
    pid = resolve_screen_pid(identifier)

    if is_pid(pid) and Process.alive?(pid) do
      screen = resolve_screen_module(pid, identifier)
      render_id = resolve_screen_render_id(pid)

      address =
        Dala.Event.Address.new(screen: screen, widget: widget, id: id, render_id: render_id)

      send(pid, {:dala_event, address, event, payload})
    end

    :ok
  end

  defp resolve_screen_pid(pid) when is_pid(pid), do: pid

  defp resolve_screen_pid(identifier) when is_atom(identifier) do
    Process.whereis(identifier) ||
      case Dala.Screen.Manager.dispatch(identifier, :__ping__) do
        :ok -> nil
        _ -> nil
      end
  end

  defp resolve_screen_pid(_), do: Process.whereis(:dala_screen)

  defp resolve_screen_module(pid, fallback) do
    try do
      GenServer.call(pid, :get_current_module)
    catch
      _, _ -> fallback
    end
  end

  defp resolve_screen_render_id(pid) do
    try do
      socket = GenServer.call(pid, :get_socket)

      case socket do
        %Dala.Socket{} -> Dala.Socket.get_dala(socket, :render_id, 1)
        %{__dala__: %{render_id: id}} -> id
        _ -> 1
      end
    catch
      _, _ -> 1
    end
  end

  @doc """
  Return the current socket state of a running screen.
  Intended for testing and debugging — not for production app logic.
  """
  @spec get_socket(pid()) :: Dala.Socket.t()
  def get_socket(pid) do
    GenServer.call(pid, :get_socket)
  end

  # ── GenServer callbacks ───────────────────────────────────────────────────

  @impl GenServer
  def init({screen_module, params, render_mode, platform, nif}) do
    socket = Dala.Socket.new(screen_module, platform: platform, nif: nif)

    # Register under :dala_screen so C-layer dala_handle_back() can find us.
    # Only in :render mode (production); tests use :no_render and run without a NIF.
    if render_mode == :render, do: Process.register(self(), :dala_screen)

    socket =
      if render_mode == :render do
        Dala.Socket.assign(socket, :safe_area, safe_area_for_platform(platform))
      else
        Dala.Socket.assign(socket, :safe_area, safe_area_for_platform(:android))
      end

    case screen_module.mount(params, %{}, socket) do
      {:ok, mounted_socket} ->
        maybe_pubsub_subscribe(screen_module)

        final_socket =
          if render_mode == :render do
            # Check for a notification that launched the app from a killed state.
            # Send it to self() so it arrives via handle_info after init returns,
            # consistent with foreground notification delivery.
            if function_exported?(nif, :take_launch_notification, 0) do
              case nif.take_launch_notification() do
                :none -> :ok
                json -> send(self(), Dala.Message.Internal.launch_notification(json))
              end
            end

            do_render(screen_module, mounted_socket)
          else
            mounted_socket
          end

        # Register with screen manager
        screen_id = Dala.Screen.Manager.next_id()
        screen_name = final_socket.assigns[:name]
        Dala.Screen.Manager.register(screen_id, screen_name, self(), screen_module)

        {:ok, {screen_module, final_socket, [], render_mode, screen_id}}

      {:error, reason} ->
        Dala.Platform.Native.log(
          "Dala.Screen: mount failed for #{inspect(screen_module)}: #{inspect(reason)}"
        )

        {:stop, reason}

      {:stop, reason} ->
        Dala.Platform.Native.log(
          "Dala.Screen: mount halted for #{inspect(screen_module)}: #{inspect(reason)}"
        )

        {:stop, reason}
    end
  end

  @impl GenServer
  def terminate(reason, {module, socket, _nav_history, _render_mode, _screen_id}) do
    maybe_pubsub_unsubscribe(module)
    Dala.Screen.Manager.unregister(self())

    if function_exported?(module, :terminate, 2) do
      module.terminate(reason, socket)
    end
  end

  @impl GenServer
  def handle_call(
        {:event, event, params},
        _from,
        {module, socket, nav_history, render_mode, screen_id}
      ) do
    case module.handle_event(event, params, socket) do
      {:noreply, new_socket} ->
        {module, new_socket, nav_history, transition} =
          apply_nav_action(module, new_socket, nav_history)

        new_socket =
          if render_mode == :render do
            do_render(module, new_socket, transition)
          else
            new_socket
          end

        {:reply, :ok, {module, new_socket, nav_history, render_mode, screen_id}}

      {:reply, _response, new_socket} ->
        {module, new_socket, nav_history, transition} =
          apply_nav_action(module, new_socket, nav_history)

        new_socket =
          if render_mode == :render do
            do_render(module, new_socket, transition)
          else
            new_socket
          end

        {:reply, :ok, {module, new_socket, nav_history, render_mode, screen_id}}
    end
  end

  @doc """
  Apply a navigation action directly. Used by `Dala.Test` to drive navigation
  programmatically without needing a UI event. Synchronous — the caller blocks
  until the navigation (and re-render, in production mode) completes.

  Valid actions mirror the `Dala.Socket` navigation functions:
  - `{:push, dest, params}` — push a new screen
  - `{:pop}` — pop to the previous screen
  - `{:pop_to, dest}` — pop to a specific screen in history
  - `{:pop_to_root}` — pop to the root of the current stack
  - `{:reset, dest, params}` — replace the entire nav stack
  """
  def handle_call(
        {:navigate, nav_action},
        _from,
        {module, socket, nav_history, render_mode, screen_id}
      ) do
    socket = Dala.Socket.put_dala(socket, :nav_action, nav_action)

    {new_module, new_socket, new_history, transition} =
      apply_nav_action(module, socket, nav_history)

    new_socket =
      if render_mode == :render do
        do_render(new_module, new_socket, transition)
      else
        new_socket
      end

    {:reply, :ok, {new_module, new_socket, new_history, render_mode, screen_id}}
  end

  def handle_call(:get_socket, _from, {_module, socket, _nav_history, _mode, _screen_id} = state) do
    {:reply, socket, state}
  end

  def handle_call(:inspect, _from, {module, socket, nav_history, _mode, _screen_id} = state) do
    tree = module.render(socket.assigns)

    info = %{
      screen: module,
      assigns: socket.assigns,
      nav_history: Enum.map(nav_history, fn {mod, _} -> mod end),
      tree: tree
    }

    {:reply, info, state}
  end

  def handle_call(
        :get_current_module,
        _from,
        {module, _socket, _nav_history, _mode, _screen_id} = state
      ) do
    {:reply, module, state}
  end

  def handle_call(
        :get_nav_history,
        _from,
        {_module, _socket, nav_history, _mode, _screen_id} = state
      ) do
    {:reply, nav_history, state}
  end

  # Notification that launched the app from a killed state.
  # Decoded from JSON and re-dispatched as the standard {:notification, map} message.
  # Hot-reload trigger sent by dala_dev after a dist push. Re-render with current code.
  @impl GenServer
  def handle_cast(:__dala_hot_reload__, {module, socket, nav_history, render_mode, screen_id}) do
    new_socket =
      if render_mode == :render do
        do_render(module, socket, :hot_reload)
      else
        socket
      end

    {:noreply, {module, new_socket, nav_history, render_mode, screen_id}}
  end

  # System back gesture (Android hardware/swipe, iOS edge-pan).
  # Handled here — before the user's handle_info — so every screen gets back
  # navigation for free without implementing anything.
  # If a WebView is present and has internal history, navigate within it first
  # before popping the Dala nav stack.
  @impl GenServer
  def handle_info({:dala, :back}, {module, socket, nav_history, render_mode, screen_id}) do
    if render_mode == :render && Dala.Platform.Native.webview_can_go_back() do
      Dala.Platform.Native.webview_go_back()
      {:noreply, {module, socket, nav_history, render_mode, screen_id}}
    else
      {module, new_socket, new_history, transition} =
        if nav_history == [] do
          if render_mode == :render, do: Dala.Platform.Native.exit_app()
          {module, socket, [], :none}
        else
          apply_nav_action(
            module,
            Dala.Socket.put_dala(socket, :nav_action, {:pop}),
            nav_history
          )
        end

      new_socket =
        if render_mode == :render do
          do_render(module, new_socket, transition)
        else
          new_socket
        end

      {:noreply, {module, new_socket, new_history, render_mode, screen_id}}
    end
  end

  # Canonical native event reference delivered by the Rust bridge.
  def handle_info(
        {:dala_native_event, reg_id, kind_byte, payload},
        {module, socket, nav_history, render_mode, screen_id} = state
      ) do
    registry = Dala.Socket.get_dala(socket, :event_registry, %{})

    case Dala.Ui.EventRegistry.resolve(registry, reg_id) do
      {:ok, %{address: address, target_pid: target_pid, kind: registered_kind}} ->
        kind = Dala.Ui.Renderer.Protocol.byte_to_event_kind(kind_byte)

        cond do
          is_nil(kind) ->
            Logger.debug(fn ->
              "[Dala.Screen] dropping native event with unknown kind #{inspect(kind_byte)}"
            end)

            {:noreply, state}

          kind != registered_kind ->
            Logger.debug(fn ->
              "[Dala.Screen] dropping mismatched native event #{inspect(kind)} for #{inspect(registered_kind)}"
            end)

            {:noreply, state}

          target_pid == self() ->
            deliver_canonical_event(
              module,
              socket,
              address,
              kind,
              payload,
              nav_history,
              render_mode,
              screen_id
            )

          true ->
            if Process.alive?(target_pid) do
              Dala.Event.dispatch(target_pid, address, kind, payload)
            else
              Logger.debug(fn ->
                "[Dala.Screen] dropping #{inspect(kind)} event for " <>
                  "#{Dala.Event.Address.to_string(address)}: target process is not alive"
              end)
            end

            {:noreply, state}
        end

      :error ->
        Logger.debug(fn ->
          "[Dala.Screen] dropping stale native event reg_id=#{inspect(reg_id)}"
        end)

        {:noreply, state}
    end
  end

  # Canonical event envelope delivered directly (e.g. external dispatch or tests).
  def handle_info(
        {:dala_event, %Dala.Event.Address{} = address, event, payload},
        {module, socket, nav_history, render_mode, screen_id}
      ) do
    deliver_canonical_event(
      module,
      socket,
      address,
      event,
      payload,
      nav_history,
      render_mode,
      screen_id
    )
  end

  # Legacy synthetic UI event shapes (tests/tools). Native delivery is canonical.
  def handle_info({:tap, {:list, id, :select, index}}, state) do
    handle_legacy_ui_event({:tap, {:list, id, :select, index}}, state)
  end

  def handle_info({:tap, tag}, state), do: handle_legacy_ui_event({:tap, tag}, state)

  def handle_info({:change, tag, value}, state),
    do: handle_legacy_ui_event({:change, tag, value}, state)

  def handle_info({:focus, tag}, state), do: handle_legacy_ui_event({:focus, tag}, state)

  def handle_info({:blur, tag}, state), do: handle_legacy_ui_event({:blur, tag}, state)

  def handle_info({:submit, tag}, state), do: handle_legacy_ui_event({:submit, tag}, state)

  def handle_info({:select, tag}, state), do: handle_legacy_ui_event({:select, tag}, state)

  # A component's state changed — re-render so the native view gets fresh props.
  def handle_info(
        {:component_changed, _id, _module},
        {module, socket, nav_history, render_mode, screen_id}
      ) do
    new_socket =
      if render_mode == :render do
        do_render(module, socket, :component_changed)
      else
        socket
      end

    {:noreply, {module, new_socket, nav_history, render_mode, screen_id}}
  end

  def handle_info(message, {module, socket, nav_history, render_mode, screen_id}) do
    case maybe_pubsub_handle(module, message, socket) do
      {:handled, {:noreply, new_socket}} ->
        handle_info_result(module, new_socket, nav_history, render_mode, screen_id)

      :passthrough ->
        payload = inbound_payload(module, message)
        new_socket = invoke_inbound_callback(module, payload, socket)
        handle_info_result(module, new_socket, nav_history, render_mode, screen_id)
    end
  end

  defp invoke_inbound_callback(module, {:dala_message, %Dala.Message{} = message}, socket) do
    if exports_handle_message?(module) do
      callback_socket(module.handle_message(message, socket))
    else
      callback_socket(module.handle_info({:dala_message, message}, socket))
    end
  end

  defp invoke_inbound_callback(module, payload, socket) do
    callback_socket(module.handle_info(payload, socket))
  end

  defp callback_socket({:noreply, socket}), do: socket
  defp callback_socket({:reply, _response, socket}), do: socket

  defp exports_handle_message?(module) do
    is_atom(module) and not is_nil(module) and Code.ensure_loaded?(module) and
      function_exported?(module, :handle_message, 2)
  end

  defp inbound_payload(_module, {:dala_message, %Dala.Message{}} = envelope), do: envelope

  defp inbound_payload(module, message) do
    case message_delivery(module) do
      :envelope ->
        case Dala.Message.Ingress.classify(message) do
          {:ok, envelope} ->
            Dala.Message.Trace.broadcast(envelope)
            {:dala_message, envelope}

          :passthrough ->
            Dala.Message.Ingress.legacy_message(message)
        end

      _legacy ->
        if Dala.Message.Trace.enabled?() do
          case Dala.Message.Ingress.classify(message) do
            {:ok, envelope} -> Dala.Message.Trace.broadcast(envelope)
            :passthrough -> :ok
          end
        end

        Dala.Message.Ingress.legacy_message(message)
    end
  end

  defp message_delivery(module) do
    if function_exported?(module, :__dala_message_delivery__, 0) do
      module.__dala_message_delivery__()
    else
      :legacy
    end
  end

  defp handle_info_result(module, new_socket, nav_history, render_mode, screen_id) do
    {module, new_socket, nav_history, transition} =
      apply_nav_action(module, new_socket, nav_history)

    new_socket =
      if render_mode == :render do
        do_render(module, new_socket, transition)
      else
        new_socket
      end

    {:noreply, {module, new_socket, nav_history, render_mode, screen_id}}
  end

  defp maybe_pubsub_handle(module, message, socket) do
    if function_exported?(module, :__dala_pubsub_handle__, 2) do
      module.__dala_pubsub_handle__(message, socket)
    else
      :passthrough
    end
  end

  defp maybe_pubsub_subscribe(module) do
    if function_exported?(module, :__dala_pubsub_subscribe__, 0) do
      module.__dala_pubsub_subscribe__()
    end

    :ok
  end

  defp maybe_pubsub_unsubscribe(module) do
    if function_exported?(module, :__dala_pubsub_unsubscribe__, 0) do
      module.__dala_pubsub_unsubscribe__()
    end

    :ok
  end

  # ── Navigation ────────────────────────────────────────────────────────────

  # Inspect the socket's nav_action and execute it, returning
  # {new_module, new_socket, new_nav_history, transition}.
  defp apply_nav_action(module, socket, nav_history) do
    case socket.__dala__.nav_action do
      nil ->
        {module, socket, nav_history, :none}

      {:push, dest, params} ->
        new_module = resolve_module(dest)
        platform = socket.__dala__.platform

        new_base =
          Dala.Socket.new(new_module, platform: platform)
          |> Dala.Socket.assign(:safe_area, socket.assigns.safe_area)

        {:ok, mounted} = new_module.mount(params, %{}, new_base)
        saved = {module, clear_nav_action(socket)}
        {new_module, mounted, [saved | nav_history], :push}

      {:pop} ->
        case nav_history do
          [{prev_module, prev_socket} | rest] ->
            {prev_module, prev_socket, rest, :pop}

          [] ->
            {module, clear_nav_action(socket), [], :none}
        end

      {:pop_to_root} ->
        case Enum.reverse(nav_history) do
          [{root_module, root_socket} | _] ->
            {root_module, root_socket, [], :pop}

          [] ->
            {module, clear_nav_action(socket), [], :none}
        end

      {:pop_to, dest} ->
        target = resolve_module(dest)

        case pop_to_module(nav_history, target) do
          {:found, prev_module, prev_socket, rest} ->
            {prev_module, prev_socket, rest, :pop}

          :not_found ->
            {module, clear_nav_action(socket), nav_history, :none}
        end

      {:reset, dest, params} ->
        new_module = resolve_module(dest)
        platform = socket.__dala__.platform

        new_base =
          Dala.Socket.new(new_module, platform: platform)
          |> Dala.Socket.assign(:safe_area, socket.assigns.safe_area)

        {:ok, mounted} = new_module.mount(params, %{}, new_base)
        {new_module, mounted, [], :reset}

      {:switch_tab, _tab} ->
        # Tab switching is handled renderer-side; clear the action.
        {module, clear_nav_action(socket), nav_history, :none}
    end
  end

  defp resolve_module(dest) when is_atom(dest) do
    case Code.ensure_loaded(dest) do
      {:module, ^dest} ->
        # dest is a loaded module — use it directly
        dest

      _ ->
        # dest is a registered screen name atom — look up in registry
        case Dala.Nav.Registry.lookup(dest) do
          {:ok, module} ->
            module

          {:error, :not_found} ->
            raise ArgumentError,
                  "Dala.Screen: unknown navigation destination #{inspect(dest)}. " <>
                    "Register it via Dala.Nav.Registry.register/2 or declare it in " <>
                    "your App.navigation/1."
        end
    end
  end

  defp pop_to_module([], _target), do: :not_found

  defp pop_to_module([{module, socket} | rest], target) do
    if module == target do
      {:found, module, socket, rest}
    else
      pop_to_module(rest, target)
    end
  end

  defp clear_nav_action(socket) do
    Dala.Socket.put_dala(socket, :nav_action, nil)
  end

  defp handle_legacy_ui_event(message, {module, socket, nav_history, render_mode, screen_id}) do
    render_id = Dala.Socket.get_dala(socket, :render_id, 1)

    case Dala.Event.Bridge.legacy_to_canonical(message, module, render_id: render_id) do
      {:ok, {:dala_event, address, event, payload}} ->
        deliver_canonical_event(
          module,
          socket,
          address,
          event,
          payload,
          nav_history,
          render_mode,
          screen_id
        )

      :passthrough ->
        payload = inbound_payload(module, message)
        new_socket = invoke_inbound_callback(module, payload, socket)
        handle_info_result(module, new_socket, nav_history, render_mode, screen_id)
    end
  end

  defp deliver_canonical_event(
         module,
         socket,
         %Dala.Event.Address{} = address,
         event,
         payload,
         nav_history,
         render_mode,
         screen_id
       ) do
    result =
      case event_delivery(module) do
        :legacy ->
          case Dala.Event.Legacy.translate(address, event, payload) do
            {:handle_event, legacy_event, params} ->
              module.handle_event(legacy_event, params, socket)

            {:handle_info, message} ->
              module.handle_info(message, socket)
          end

        _canonical ->
          if function_exported?(module, :handle_event, 4) do
            module.handle_event(address, event, payload, socket)
          else
            raise "screen #{inspect(module)} must implement handle_event/4 " <>
                    "or opt into `use Dala.Screen, event_delivery: :legacy`"
          end
      end

    case result do
      {:noreply, new_socket} ->
        finish_ui_event(module, new_socket, nav_history, render_mode, screen_id)

      {:reply, _response, new_socket} ->
        finish_ui_event(module, new_socket, nav_history, render_mode, screen_id)
    end
  end

  defp event_delivery(module) do
    if function_exported?(module, :__dala_event_delivery__, 0) do
      module.__dala_event_delivery__()
    else
      :canonical
    end
  end

  defp finish_ui_event(module, socket, nav_history, render_mode, screen_id) do
    {new_module, new_socket, new_history, transition} =
      apply_nav_action(module, socket, nav_history)

    new_socket =
      if render_mode == :render do
        do_render(new_module, new_socket, transition)
      else
        new_socket
      end

    {:noreply, {new_module, new_socket, new_history, render_mode, screen_id}}
  end

  # ── Render pipeline ───────────────────────────────────────────────────────

  defp do_render(module, socket, transition \\ :none) do
    socket = ensure_safe_area(socket)

    if render_needed?(socket, transition) do
      render_patch_cycle(module, socket, transition)
    else
      # Nothing changed: keep existing UI but clear changed so stale keys don't leak.
      Dala.Socket.clear_changed(socket)
    end
  end

  # Renders when assigns changed or when navigation/hot-reload forces a frame.
  defp render_needed?(socket, transition) do
    navigation_forced? = transition != :none
    assigns_changed? = MapSet.size(socket.__dala__.changed) > 0
    assigns_changed? or navigation_forced?
  end

  # Full render cycle using diff/patch dispatch (falls back inside renderer when needed).
  defp render_patch_cycle(module, socket, transition) do
    platform = socket.__dala__.platform
    list_renderers = Map.get(socket.__dala__, :list_renderers, %{})

    {raw_tree, active_component_keys} =
      module.render(socket.assigns)
      |> Dala.Ui.List.expand(list_renderers, self(), socket.assigns)
      |> Dala.Ui.NativeView.expand(self(), platform)

    Dala.Ui.NativeView.Registry.reconcile(self(), active_component_keys)

    generation = Dala.Ui.EventRegistry.next_generation()

    scope = %{
      screen_pid: self(),
      screen_module: module,
      screen: module,
      component_chain: [],
      component_path: []
    }

    {tree, registry, generation} =
      Dala.Ui.EventRegistry.prepare_tree(raw_tree, scope, generation)

    old_tree = Dala.Socket.get_dala(socket, :last_tree)
    nif = Map.get(socket.__dala__, :nif, Dala.Platform.Native)

    {:ok, _patches} =
      Dala.Renderer.render_patches(
        old_tree,
        tree,
        platform,
        nif,
        transition,
        generation
      )

    new_node = Dala.Node.from_map(tree, "root")

    socket
    |> Dala.Socket.put_dala(:last_tree, new_node)
    |> Dala.Socket.put_dala(:event_registry, registry)
    |> Dala.Socket.put_dala(:render_id, generation)
    |> Dala.Socket.clear_changed()
    |> Dala.Socket.put_root_view(:rendered)
  end

  @doc """
  Ensure the socket has a `:safe_area` assign populated.

  On iOS, reads the safe area insets from the platform NIF.
  On Android and in test mode, sets all insets to 0.0.

  If the socket already has a `:safe_area` assign, returns it unchanged.
  """
  @spec ensure_safe_area(Dala.Socket.t()) :: Dala.Socket.t()
  def ensure_safe_area(socket) do
    if Map.has_key?(socket.assigns, :safe_area) do
      socket
    else
      platform = socket.__dala__.platform
      safe_area = safe_area_for_platform(platform)
      Dala.Socket.assign(socket, :safe_area, safe_area)
    end
  end

  @doc """
  Return safe area insets for the given platform.

  iOS: reads from the platform NIF.
  Other: returns zeroed insets.

  Useful for testing and for code that needs safe area values without a socket.
  """
  @spec safe_area_for_platform(atom()) :: map()
  def safe_area_for_platform(:ios) do
    {t, r, b, l} = Dala.Platform.Native.safe_area()
    %{top: t, right: r, bottom: b, left: l}
  end

  def safe_area_for_platform(_) do
    %{top: 0.0, right: 0.0, bottom: 0.0, left: 0.0}
  end
end

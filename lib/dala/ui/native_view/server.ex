defmodule Dala.Ui.NativeView.Server do
  @compile {:nowarn_undefined, [:Nx]}
  @moduledoc false
  # GenServer wrapping a Dala.Ui.NativeView module. Each native_view instance on a
  # screen gets its own process. Started unlinked (isolated from the screen).

  use GenServer
  require Logger

  @doc "Start a component process (not linked to the caller)."
  @spec start(keyword()) :: {:ok, pid()} | {:error, term()}
  def start(opts) do
    GenServer.start(__MODULE__, opts)
  end

  @doc "Get the current rendered props from the component."
  @spec render_props(pid()) :: map()
  def render_props(pid), do: GenServer.call(pid, :render_props)

  @doc "Get the persistent NIF handle allocated at mount time."
  @spec get_handle(pid()) :: integer()
  def get_handle(pid), do: GenServer.call(pid, :get_handle)

  @doc "Update the component with new props from the parent screen re-render."
  @spec update(pid(), map()) :: :ok
  def update(pid, props), do: GenServer.cast(pid, {:update, props})

  @doc "Deliver a native event to the component (called from the NIF callback path)."
  @spec dispatch(pid(), String.t(), map()) :: :ok
  def dispatch(pid, event, payload), do: GenServer.cast(pid, {:event, event, payload})

  # ── GenServer ──────────────────────────────────────────────────────────────

  @impl GenServer
  def init(opts) do
    module = opts[:module]
    id = opts[:id]
    screen_pid = opts[:screen_pid]
    props = opts[:props]
    platform = opts[:platform]

    socket =
      Dala.Socket.new(screen_module(module),
        platform: platform,
        screen_pid: screen_pid,
        component_id: id
      )

    case component_mount(module, props, socket) do
      {:ok, socket} ->
        Dala.Ui.NativeView.Registry.register(screen_pid, id, module, self())

        handle =
          if platform != :no_render do
            Dala.Platform.Native.register_component(self())
          else
            0
          end

        {:ok,
         %{
           module: module,
           socket: socket,
           screen_pid: screen_pid,
           id: id,
           handle: handle,
           props: props
         }}

      {:error, reason} ->
        {:stop, reason}
    end
  end

  # Plugin components (registered via Dala.Plugin) are opaque to the BEAM:
  # the native side owns their rendering, keyed by the component type. Their
  # "module" here is the {:plugin_component, type} tuple.
  defp plugin_component?({:plugin_component, _type}), do: true
  defp plugin_component?(_), do: false

  defp screen_module({:plugin_component, type}), do: :"dala_plugin_#{type}"
  defp screen_module(module), do: module

  defp component_mount(module, props, socket) do
    if plugin_component?(module), do: {:ok, socket}, else: module.mount(props, socket)
  end

  defp component_update(module, props, socket) do
    if plugin_component?(module), do: {:ok, socket}, else: module.update(props, socket)
  end

  defp handle_component_event(module, event, payload, screen_pid, id, state) do
    if plugin_component?(module) do
      dispatch_plugin_component_event(module, event, payload)
      send(screen_pid, Dala.Message.Internal.component_changed(id, module))
      {:noreply, state}
    else
      new_socket = component_event(module, event, payload, state.socket)
      send(screen_pid, Dala.Message.Internal.component_changed(id, module))
      {:noreply, %{state | socket: new_socket}}
    end
  end

  defp dispatch_plugin_component_event({:plugin_component, type}, event, payload) do
    case Dala.Plugin.Registry.lookup_component(type) do
      {:ok, plugin} ->
        case Dala.Plugin.dispatch_event(plugin, event, payload) do
          {:ok, _state} ->
            :ok

          {:error, reason} ->
            Logger.warning(
              "Dala.Ui.NativeView.Server: plugin #{type} event #{inspect(event)} failed: #{inspect(reason)}"
            )

            :error
        end

      {:error, :not_found} ->
        :error
    end
  end

  defp component_event(module, event, payload, socket) do
    try do
      case module.handle_event(event, payload, socket) do
        {:noreply, ns} -> ns
        {:reply, _response, ns} -> ns
      end
    rescue
      error in [RuntimeError, FunctionClauseError] ->
        message = Exception.message(error)

        if is_struct(error, FunctionClauseError) or
             String.starts_with?(message, "unhandled component event") do
          Logger.warning("Dala.Ui.NativeView.Server: dropping unknown native event: #{message}")
          socket
        else
          reraise error, __STACKTRACE__
        end
    end
  end

  defp component_canonical_event(module, address, event, payload, socket) do
    try do
      normalize_callback_result(module.handle_event(address, event, payload, socket))
    rescue
      error in [RuntimeError, FunctionClauseError] ->
        message = Exception.message(error)

        if is_struct(error, FunctionClauseError) or
             String.starts_with?(message, "unhandled component event") do
          Logger.warning(
            "Dala.Ui.NativeView.Server: dropping unknown component event: #{message}"
          )

          socket
        else
          reraise error, __STACKTRACE__
        end
    end
  end

  defp decode_component_payload(payload_json) when is_binary(payload_json) do
    case Jason.decode(payload_json) do
      {:ok, payload} when is_map(payload) -> {:ok, payload}
      {:ok, other} -> {:ok, %{"value" => other}}
      {:error, _} -> :error
    end
  end

  defp decode_component_payload(_), do: :error

  defp handle_info_message(module, message, socket) do
    if plugin_component?(module) do
      socket
    else
      invoke_info_callback(module, message, socket)
    end
  end

  defp invoke_info_callback(
         module,
         {:dala_message, %Dala.Message{} = contract_message},
         socket
       ) do
    if callback_exported?(module, :handle_message, 2) do
      normalize_callback_result(module.handle_message(contract_message, socket))
    else
      normalize_callback_result(module.handle_info({:dala_message, contract_message}, socket))
    end
  end

  defp invoke_info_callback(module, message, socket) do
    normalize_callback_result(module.handle_info(message, socket))
  end

  defp normalize_callback_result({:noreply, ns}), do: ns
  defp normalize_callback_result({:reply, _response, ns}), do: ns

  defp callback_exported?(module, fun, arity) do
    is_atom(module) and not is_nil(module) and Code.ensure_loaded?(module) and
      function_exported?(module, fun, arity)
  end

  defp component_render(module, assigns, state) do
    if plugin_component?(module), do: Map.get(state, :props, %{}), else: module.render(assigns)
  end

  @impl GenServer
  def handle_call(:render_props, _from, %{module: module, socket: socket} = state) do
    {:reply, component_render(module, socket.assigns, state), state}
  end

  def handle_call(:get_handle, _from, %{handle: handle} = state) do
    {:reply, handle, state}
  end

  @impl GenServer
  def handle_cast({:update, new_props}, %{module: module, socket: socket} = state) do
    case component_update(module, new_props, socket) do
      {:ok, new_socket} ->
        {:noreply, %{state | socket: new_socket, props: new_props}}

      {:error, reason} ->
        Logger.warning(
          "Dala.Ui.NativeView.Server: update failed for #{inspect(module)}: #{inspect(reason)}"
        )

        {:noreply, state}
    end
  end

  def handle_cast(
        {:event, event, payload},
        %{module: module, screen_pid: screen_pid, id: id} = state
      ) do
    handle_component_event(module, event, payload, screen_pid, id, state)
  end

  @impl GenServer
  def handle_info(
        {:component_event, event, payload_json},
        %{module: module, screen_pid: screen_pid, id: id} = state
      ) do
    case decode_component_payload(payload_json) do
      {:ok, payload} ->
        handle_component_event(module, event, payload, screen_pid, id, state)

      :error ->
        Logger.warning(
          "Dala.Ui.NativeView.Server: dropping malformed component event payload for #{inspect(id)}"
        )

        {:noreply, state}
    end
  end

  def handle_info(
        {:dala_event, %Dala.Event.Address{} = address, event, payload},
        %{module: module, socket: socket, screen_pid: screen_pid, id: id} = state
      ) do
    new_socket =
      if callback_exported?(module, :handle_event, 4) do
        component_canonical_event(module, address, event, payload, socket)
      else
        handle_info_message(module, {:dala_event, address, event, payload}, socket)
      end

    send(screen_pid, Dala.Message.Internal.component_changed(id, module))
    {:noreply, %{state | socket: new_socket}}
  end

  def handle_info(
        message,
        %{module: module, socket: socket, screen_pid: screen_pid, id: id} = state
      ) do
    payload = inbound_payload(module, message)
    new_socket = handle_info_message(module, payload, socket)

    send(screen_pid, Dala.Message.Internal.component_changed(id, module))
    {:noreply, %{state | socket: new_socket}}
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

  defp message_delivery(module) when is_atom(module) and not is_nil(module) do
    if function_exported?(module, :__dala_message_delivery__, 0) do
      module.__dala_message_delivery__()
    else
      :legacy
    end
  end

  defp message_delivery(_module), do: :legacy

  @impl GenServer
  def terminate(reason, %{
        module: module,
        socket: socket,
        screen_pid: screen_pid,
        id: id,
        handle: handle
      }) do
    Dala.Ui.NativeView.Registry.deregister(screen_pid, id, module)
    if handle != 0, do: Dala.Platform.Native.deregister_component(handle)
    module.terminate(reason, socket)
  end
end

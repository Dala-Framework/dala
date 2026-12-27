defmodule Dala.Message.Internal do
  @moduledoc """
  Documented shapes for framework-internal process messages.

  These messages travel between framework processes (screens, components, the
  screen manager, and dev tooling). Framework clauses handle them before user
  `handle_info/2` callbacks, so they are not exposed as public contract
  messages. `envelope/1` adapts them to `%Dala.Message{kind: :internal}` for
  tracing and adapters.

  ## Shapes

    * `component_changed(id, module)` — `{:component_changed, id, module}`
      sent by a component server to its parent screen.
    * `back()` — `{:dala, :back}` system back gesture request.
    * `launch_notification(json)` — `{:dala_launch_notification, json}` raw
      launch notification payload from the NIF dispatcher.
    * `file_result(event, sub, json)` — `{:dala_file_result, event, sub, json}`
      Android file/camera/photo/scan result wrapper.
    * `hot_reload()` — `:__dala_hot_reload__` cast trigger.
    * `screen_lifecycle(event, payload)` — `{:dala_screen_lifecycle, event,
      payload}` lifecycle signal.
  """

  alias Dala.Message
  alias Dala.Message.Source

  @doc "Build a component-change notification."
  @spec component_changed(term(), term()) :: tuple()
  def component_changed(id, module), do: {:component_changed, id, module}

  @doc "Build a system back navigation request."
  @spec back() :: tuple()
  def back, do: {:dala, :back}

  @doc "Build a launch notification wrapper."
  @spec launch_notification(binary() | term()) :: tuple()
  def launch_notification(json), do: {:dala_launch_notification, json}

  @doc "Build a file/camera/photo/scan JSON result wrapper."
  @spec file_result(term(), term(), term()) :: tuple()
  def file_result(event, sub, json), do: {:dala_file_result, event, sub, json}

  @doc "Return the hot-reload cast trigger."
  @spec hot_reload() :: atom()
  def hot_reload, do: :__dala_hot_reload__

  @doc "Build a screen lifecycle signal."
  @spec screen_lifecycle(atom(), term()) :: tuple()
  def screen_lifecycle(event, payload \\ nil), do: {:dala_screen_lifecycle, event, payload}

  @doc """
  Convert a framework-internal message to a `%Dala.Message{kind: :internal}`
  envelope for tracing or adapters.

  Returns `{:ok, envelope}` or `:passthrough` for unknown terms.
  """
  @spec envelope(term()) :: {:ok, Message.t()} | :passthrough
  def envelope({:component_changed, id, module}) do
    build(
      %Source{kind: :ui, id: :component},
      {:internal, :component},
      :changed,
      %{id: id, module: module}
    )
  end

  def envelope({:dala, :back}) do
    build(%Source{kind: :ui, id: :screen}, {:internal, :screen}, :back, nil)
  end

  def envelope({:dala_launch_notification, json}) do
    build(
      %Source{kind: :native, id: :notifications},
      {:internal, :notification},
      :launch_notification,
      json
    )
  end

  def envelope({:dala_file_result, event, sub, json}) do
    build(
      %Source{kind: :native, id: :platform},
      {:internal, :file_result},
      to_atom_safe(event),
      %{sub: sub, json: json}
    )
  end

  def envelope(:__dala_hot_reload__) do
    build(%Source{kind: :service, id: :dev}, {:internal, :hot_reload}, :hot_reload, nil)
  end

  def envelope({:dala_screen_lifecycle, event, payload})
      when is_atom(event) and not is_nil(event) do
    build(%Source{kind: :ui, id: :screen}, {:internal, :screen}, event, payload)
  end

  def envelope(_message), do: :passthrough

  defp build(source, channel, event, payload) do
    case Message.new(
           kind: :internal,
           source: source,
           channel: channel,
           event: event,
           payload: payload
         ) do
      {:ok, envelope} -> {:ok, envelope}
      {:error, _reason} -> :passthrough
    end
  end

  defp to_atom_safe(value) when is_atom(value) and not is_nil(value), do: value
  defp to_atom_safe(nil), do: :unknown

  defp to_atom_safe(value) when is_binary(value) do
    String.to_existing_atom(value)
  rescue
    ArgumentError -> :unknown
  end

  defp to_atom_safe(_value), do: :unknown
end

defmodule Dala.Message.Ingress do
  @moduledoc """
  Normalizes native- and device-originated messages at the Elixir ingress
  boundary into canonical `Dala.Message` envelopes.

  The classifier is table-driven over the framework's existing message shapes
  (device lifecycle events, platform API results, file/launch JSON wrappers).
  Unknown or malformed terms pass through unchanged. Existing legacy tuple
  shapes are preserved by `legacy_message/1` so screens can keep their current
  `handle_info/2` clauses while opting into canonical delivery separately.
  """

  alias Dala.Message
  alias Dala.Message.Source

  @platform_subsystems [
    :camera,
    :photos,
    :files,
    :audio,
    :storage,
    :scan,
    :biometric,
    :nfc,
    :webview,
    :alert,
    :bluetooth,
    :wifi,
    :clipboard,
    :settings,
    :linking,
    :share,
    :motion,
    :location,
    :notification,
    :permission
  ]

  @type normalized :: {:ok, term(), Message.t()} | :passthrough

  @doc """
  Classify a native/device message into a canonical envelope.

  Returns `{:ok, %Dala.Message{}}` for recognized shapes and `:passthrough`
  for unknown or malformed terms.
  """
  @spec classify(term()) :: {:ok, Message.t()} | :passthrough
  def classify(message) do
    message
    |> legacy_message()
    |> classify_legacy()
  end

  @doc """
  Normalize a message, returning both the legacy delivery shape and canonical
  envelope when recognized.

  JSON wrapper messages (`{:dala_file_result, ...}`, launch notifications) are
  decoded safely with existing-atom semantics; unknown wrappers return the
  decoded legacy term via `legacy_message/1`.
  """
  @spec normalize(term()) :: normalized()
  def normalize(message) do
    legacy = legacy_message(message)

    case classify_legacy(legacy) do
      {:ok, envelope} -> {:ok, legacy, envelope}
      :passthrough -> :passthrough
    end
  end

  @doc """
  Return the user-facing legacy message shape.

  Decodes JSON wrappers safely without creating atoms from runtime strings;
  all other terms are returned unchanged.
  """
  @spec legacy_message(term()) :: term()
  def legacy_message({:dala_launch_notification, json}) do
    {:notification, decode_notification_json(json)}
  end

  def legacy_message({:dala_file_result, event, sub, json}) do
    decode_file_result(event, sub, json)
  end

  def legacy_message({:nfc, :tag, %{} = payload}) do
    raw = Map.get(payload, :raw) || Map.get(payload, "raw") || ""
    parsed = Dala.Ui.Scan.parse(to_string(raw))
    {:nfc, :tag, Map.put(payload, :parsed, parsed)}
  end

  def legacy_message(message), do: message

  defp classify_legacy({:dala_device, event}) when is_atom(event) and not is_nil(event) do
    device_envelope(:device, :device, :device, event, nil)
  end

  defp classify_legacy({:dala_device, event, payload})
       when is_atom(event) and not is_nil(event) do
    device_envelope(:device, :device, :device, event, payload)
  end

  defp classify_legacy({:dala_device_ios, event})
       when is_atom(event) and not is_nil(event) do
    device_envelope(:device, :native, :ios, event, nil, {:device, :ios})
  end

  defp classify_legacy({:dala_device_ios, event, payload})
       when is_atom(event) and not is_nil(event) do
    device_envelope(:device, :native, :ios, event, payload, {:device, :ios})
  end

  defp classify_legacy({:dala_device_android, event})
       when is_atom(event) and not is_nil(event) do
    device_envelope(:device, :native, :android, event, nil, {:device, :android})
  end

  defp classify_legacy({:dala_device_android, event, payload})
       when is_atom(event) and not is_nil(event) do
    device_envelope(:device, :native, :android, event, payload, {:device, :android})
  end

  defp classify_legacy({:permission, capability, result})
       when is_atom(capability) and not is_nil(capability) do
    platform_envelope(:permissions, capability, result)
  end

  defp classify_legacy({:permission_result, permission, result})
       when is_atom(permission) and not is_nil(permission) do
    platform_envelope(:permissions, permission, result)
  end

  defp classify_legacy({:storage, :error, operation, reason})
       when is_atom(operation) and not is_nil(operation) do
    platform_envelope(:storage, :error, %{operation: operation, reason: reason})
  end

  defp classify_legacy({:push_token, platform, token}) when is_atom(platform) do
    platform_envelope(:notifications, :push_token, %{platform: platform, token: token})
  end

  defp classify_legacy({:location, %{} = payload}),
    do: platform_envelope(:location, :update, payload)

  defp classify_legacy({:motion, %{} = payload}),
    do: platform_envelope(:motion, :update, payload)

  defp classify_legacy({:notification, %{} = payload}),
    do: platform_envelope(:notifications, :received, payload)

  defp classify_legacy({:clipboard, :ok, text}),
    do: platform_envelope(:clipboard, :ok, text)

  defp classify_legacy({:clipboard, :empty}), do: platform_envelope(:clipboard, :empty, nil)

  defp classify_legacy({:camera, :cancelled}),
    do: platform_envelope(:camera, :cancelled, nil)

  defp classify_legacy({subsystem, event}) when is_atom(subsystem) and is_atom(event) do
    if subsystem in @platform_subsystems do
      platform_envelope(subsystem, event, nil)
    else
      :passthrough
    end
  end

  defp classify_legacy({subsystem, event, payload})
       when is_atom(subsystem) and is_atom(event) do
    if subsystem in @platform_subsystems do
      platform_envelope(subsystem, event, payload)
    else
      :passthrough
    end
  end

  defp classify_legacy(_message), do: :passthrough

  defp device_envelope(kind, source_kind, source_id, event, payload, channel) do
    build(kind, %Source{kind: source_kind, id: source_id}, channel, event, payload)
  end

  defp device_envelope(kind, source_kind, source_id, event, payload) do
    device_envelope(kind, source_kind, source_id, event, payload, {:device, :lifecycle})
  end

  defp platform_envelope(subsystem, event, payload) do
    build(
      :platform,
      %Source{kind: :native, id: subsystem},
      {:platform, subsystem},
      event,
      payload
    )
  end

  defp build(kind, source, channel, event, payload) do
    case Message.new(
           kind: kind,
           source: source,
           channel: channel,
           event: event,
           payload: payload
         ) do
      {:ok, message} -> {:ok, message}
      {:error, _reason} -> :passthrough
    end
  end

  defp decode_notification_json(json) do
    case safe_decode(json) do
      map when is_map(map) ->
        source =
          case Map.get(map, "source", "local") do
            "push" -> :push
            _ -> :local
          end

        data =
          case Map.get(map, "data") do
            d when is_map(d) -> Map.new(d, fn {k, v} -> {to_atom_safe(k), v} end)
            _ -> %{}
          end

        %{
          id: Map.get(map, "id"),
          title: Map.get(map, "title"),
          body: Map.get(map, "body"),
          data: data,
          source: source
        }

      _ ->
        %{source: :local, data: %{}}
    end
  end

  defp decode_file_result(event, sub, json) do
    event_atom = to_atom_safe(event)
    sub_atom = to_atom_safe(sub)

    items =
      case safe_decode(json) do
        list when is_list(list) ->
          Enum.map(list, fn item when is_map(item) ->
            Map.new(item, fn {k, v} -> {to_atom_safe(k), v} end)
          end)

        _ ->
          []
      end

    case {event_atom, sub_atom} do
      {:camera, :photo} ->
        {:camera, :photo, List.first(items) || %{}}

      {:camera, :video} ->
        {:camera, :video, List.first(items) || %{}}

      {:camera, :cancelled} ->
        {:camera, :cancelled}

      {:photos, :picked} ->
        {:photos, :picked, items}

      {:files, :picked} ->
        {:files, :picked, items}

      {:audio, :recorded} ->
        {:audio, :recorded, List.first(items) || %{}}

      {:storage, :saved_to_library} ->
        item = List.first(items) || %{}
        {:storage, :saved_to_library, item[:path]}

      {:scan, :result} ->
        item = List.first(items) || %{}
        {:scan, :result, %{type: item[:type] |> to_atom_safe(), value: item[:value]}}

      _ ->
        {event_atom, sub_atom, items}
    end
  end

  defp safe_decode(json) when is_binary(json) do
    try do
      :json.decode(json)
    rescue
      _ -> :error
    catch
      :exit, _ -> :error
    end
  end

  defp safe_decode(_), do: :error

  defp to_atom_safe(nil), do: :unknown

  defp to_atom_safe(value) when is_binary(value) do
    String.to_existing_atom(value)
  rescue
    ArgumentError -> :unknown
  end

  defp to_atom_safe(value) when is_atom(value), do: value
  defp to_atom_safe(_), do: :unknown
end

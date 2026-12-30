defmodule Dala.Event.Legacy do
  @moduledoc """
  Opt-in translation from canonical event envelopes to the legacy screen
  callbacks (`handle_event/3`) used before the canonical event model.

  Screens must opt in with `use Dala.Screen, event_delivery: :legacy`.
  """

  alias Dala.Event.Address

  @typedoc "Result of translating a canonical event for a legacy screen."
  @type translation ::
          {:handle_event, term(), map()}
          | {:handle_info, term()}

  @spec translate(Address.t(), atom(), term()) :: translation()
  def translate(%Address{widget: :list, instance: instance, id: id}, :select, _payload)
      when not is_nil(instance) do
    {:handle_info, {:select, id, instance}}
  end

  def translate(%Address{id: id}, :tap, _payload), do: {:handle_event, id, %{}}

  def translate(%Address{id: id}, :change, payload),
    do: {:handle_event, {:change, id, payload}, %{"value" => payload}}

  def translate(%Address{id: id}, event, _payload)
      when event in [:focus, :blur, :submit, :action, :dismiss] do
    {:handle_event, id, %{}}
  end

  def translate(%Address{id: id}, :select, nil), do: {:handle_event, id, %{}}

  def translate(%Address{id: id}, :select, payload),
    do: {:handle_event, {:select, id, payload}, %{}}

  def translate(%Address{id: id}, :compose, payload) do
    params = if is_map(payload), do: stringify_keys(payload), else: %{}
    {:handle_event, {:compose, id, payload}, params}
  end

  def translate(%Address{id: id}, event, _payload)
      when event in [:long_press, :double_tap] do
    {:handle_event, {event, id}, %{}}
  end

  def translate(%Address{id: id}, :swipe, payload) do
    case direction(payload) do
      nil -> {:handle_event, {:swipe, id}, %{}}
      dir -> {:handle_event, {:swipe, id, dir}, %{}}
    end
  end

  def translate(%Address{id: id}, event, _payload)
      when event in [:swipe_left, :swipe_right, :swipe_up, :swipe_down] do
    {:handle_event, {event, id}, %{}}
  end

  def translate(%Address{id: id}, event, payload)
      when event in [:scroll, :drag, :pinch, :rotate, :pointer_move] do
    {:handle_event, {event, id, payload}, %{}}
  end

  def translate(%Address{id: id}, event, _payload)
      when event in [
             :scroll_began,
             :scroll_ended,
             :scroll_settled,
             :top_reached,
             :scrolled_past,
             :end_reached
           ] do
    {:handle_event, {event, id}, %{}}
  end

  def translate(%Address{id: id}, _event, _payload), do: {:handle_event, id, %{}}

  defp direction(payload) when is_map(payload) do
    Map.get(payload, :direction) || Map.get(payload, "direction")
  end

  defp direction(_), do: nil

  defp stringify_keys(map) do
    Map.new(map, fn {key, value} ->
      {if(is_atom(key), do: Atom.to_string(key), else: key), value}
    end)
  end
end

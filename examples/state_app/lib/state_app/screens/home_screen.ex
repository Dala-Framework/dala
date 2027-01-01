defmodule StateApp.HomeScreen do
  @moduledoc """
  Persistent state demo backed by `Dala.Platform.State`.
  """
  use Dala.Screen, event_delivery: :legacy

  @items_key :state_app_items
  @counter_key :state_app_counter
  @name_key :state_app_last_name

  def handle_info(:__init__, socket) do
    items = Dala.Platform.State.get(@items_key, [])
    counter = Dala.Platform.State.get(@counter_key, 0)
    last_name = Dala.Platform.State.get(@name_key, "")

    {:noreply,
     socket
     |> Dala.Socket.assign(:items, items)
     |> Dala.Socket.assign(:counter, counter)
     |> Dala.Socket.assign(:name, "")
     |> Dala.Socket.assign(:last_name, last_name)
     |> Dala.Socket.assign(:status, "Loaded #{length(items)} item(s) from Dala.Platform.State.")}
  end

  def render(assigns) do
    assigns =
      Map.merge(
        %{items: [], counter: 0, name: "", last_name: "", status: "Loading..."},
        assigns
      )

    %{
      type: :scroll,
      props: %{background: :background},
      children: [
        %{
          type: :column,
          props: %{padding: 20, gap: 14, background: :background},
          children: [
            header(),
            status_card(assigns),
            counter_card(assigns),
            add_item_card(assigns),
            items_card(assigns),
            tips_card()
          ]
        }
      ]
    }
  end

  defp header do
    %{
      type: :column,
      props: %{gap: 4},
      children: [
        %{type: :text, props: %{text: "Persistent State", text_size: :xl, font_weight: "bold", text_color: :on_surface}},
        %{
          type: :text,
          props: %{
            text: "Everything below is saved with Dala.Platform.State and restored on restart.",
            text_size: :sm,
            text_color: :muted
          }
        }
      ]
    }
  end

  defp status_card(assigns) do
    %{
      type: :box,
      props: %{background: :surface, padding: 16, corner_radius: 18, border_color: :border, border_width: 1},
      children: [
        %{
          type: :column,
          props: %{gap: 8},
          children: [
            %{type: :text, props: %{text: "Storage status", text_size: :sm, font_weight: "semibold", text_color: :on_surface}},
            %{type: :text, props: %{text: assigns.status, text_size: :sm, text_color: :muted}},
            %{type: :text, props: %{text: "Last saved name: #{blank_to_dash(assigns.last_name)}", text_size: :sm, text_color: :muted}},
            %{type: :text, props: %{text: "Persisted items: #{length(assigns.items)} • Counter: #{assigns.counter}", text_size: :sm, text_color: :muted}}
          ]
        }
      ]
    }
  end

  defp counter_card(assigns) do
    %{
      type: :box,
      props: %{background: :surface, padding: 16, corner_radius: 18, border_color: :border, border_width: 1},
      children: [
        %{
          type: :column,
          props: %{gap: 10},
          children: [
            %{type: :text, props: %{text: "Counter (persisted)", text_size: :sm, font_weight: "semibold", text_color: :on_surface}},
            %{type: :text, props: %{text: "#{assigns.counter}", text_size: :"4xl", font_weight: "bold", text_color: :on_surface}},
            %{
              type: :row,
              props: %{gap: 10},
              children: [
                button("-1", :dec, :surface),
                button("+1", :inc, :primary),
                button("Reset", :reset_counter, :surface)
              ]
            }
          ]
        }
      ]
    }
  end

  defp add_item_card(assigns) do
    %{
      type: :box,
      props: %{background: :surface, padding: 16, corner_radius: 18, border_color: :border, border_width: 1},
      children: [
        %{
          type: :column,
          props: %{gap: 10},
          children: [
            %{type: :text, props: %{text: "Items (persisted list)", text_size: :sm, font_weight: "semibold", text_color: :on_surface}},
            %{
              type: :text_field,
              props: %{
                text: assigns.name,
                placeholder: "Type an item name...",
                on_change: :name_changed,
                background: :background,
                text_color: :on_surface,
                border_color: :border,
                border_width: 1,
                padding: 12,
                corner_radius: 10
              }
            },
            %{
              type: :row,
              props: %{gap: 10},
              children: [
                button("Add item", :add_item, :primary),
                button("Remove last", :remove_last, :surface)
              ]
            },
            button("Clear all saved items", :clear_items, :danger)
          ]
        }
      ]
    }
  end

  defp items_card(assigns) do
    children =
      [
        %{type: :text, props: %{text: "Saved items", text_size: :sm, font_weight: "semibold", text_color: :on_surface}}
      ] ++ render_items(assigns.items)

    %{
      type: :box,
      props: %{background: :surface, padding: 16, corner_radius: 18, border_color: :border, border_width: 1},
      children: [
        %{type: :column, props: %{gap: 8}, children: children}
      ]
    }
  end

  defp tips_card do
    %{
      type: :box,
      props: %{background: :surface, padding: 16, corner_radius: 18, border_color: :border, border_width: 1},
      children: [
        %{
          type: :column,
          props: %{gap: 6},
          children: [
            %{type: :text, props: %{text: "Try this", text_size: :sm, font_weight: "semibold", text_color: :on_surface}},
            %{type: :text, props: %{text: "1. Add a few items and change the counter.", text_size: :sm, text_color: :muted}},
            %{type: :text, props: %{text: "2. Restart/reopen the app.", text_size: :sm, text_color: :muted}},
            %{type: :text, props: %{text: "3. Confirm values were restored from Dala.Platform.State.", text_size: :sm, text_color: :muted}}
          ]
        }
      ]
    }
  end

  defp render_items([]) do
    [
      %{
        type: :text,
        props: %{
          text: "No items yet. Add one, then restart the app to confirm persistence.",
          text_size: :sm,
          text_color: :muted
        }
      }
    ]
  end

  defp render_items(items) do
    items
    |> Enum.with_index(1)
    |> Enum.map(fn {item, index} ->
      %{
        type: :row,
        props: %{gap: 10, align: :center},
        children: [
          %{type: :text, props: %{text: "#{index}. #{item.name}", text_size: :sm, text_color: :on_surface}}
        ]
      }
    end)
  end

  defp button(text, tap, style) do
    {bg, fg, border} =
      case style do
        :primary -> {:primary, :on_primary, :primary}
        :danger -> {:surface, "#dc2626", "#dc2626"}
        _ -> {:surface, :on_surface, :border}
      end

    %{
      type: :button,
      props: %{
        text: text,
        on_tap: tap,
        background: bg,
        text_color: fg,
        border_color: border,
        border_width: 1,
        padding: 12,
        corner_radius: 10
      }
    }
  end

  # --- Events ---

  def handle_event(:name_changed, value, socket) when is_binary(value) do
    {:noreply, Dala.Socket.assign(socket, :name, value)}
  end

  def handle_event(:name_changed, %{"value" => value}, socket) when is_binary(value) do
    {:noreply, Dala.Socket.assign(socket, :name, value)}
  end

  def handle_event(:name_changed, _params, socket), do: {:noreply, socket}

  def handle_event(:add_item, _params, socket) do
    name = String.trim(socket.assigns.name)

    if name == "" do
      {:noreply, Dala.Socket.assign(socket, :status, "Enter a name before adding.")}
    else
      item = %{id: System.unique_integer([:positive]), name: name}
      items = socket.assigns.items ++ [item]

      Dala.Platform.State.put(@items_key, items)
      Dala.Platform.State.put(@name_key, name)

      {:noreply,
       socket
       |> Dala.Socket.assign(:items, items)
       |> Dala.Socket.assign(:name, "")
       |> Dala.Socket.assign(:last_name, name)
       |> Dala.Socket.assign(:status, "Saved \"#{name}\" to Dala.Platform.State.")}
    end
  end

  def handle_event(:remove_last, _params, socket) do
    case List.pop_at(socket.assigns.items, -1) do
      {nil, _} ->
        {:noreply, Dala.Socket.assign(socket, :status, "No items to remove.")}

      {removed, items} ->
        Dala.Platform.State.put(@items_key, items)

        {:noreply,
         socket
         |> Dala.Socket.assign(:items, items)
         |> Dala.Socket.assign(:status, "Removed \"#{removed.name}\" and saved list.")}
    end
  end

  def handle_event(:clear_items, _params, socket) do
    Dala.Platform.State.delete(@items_key)
    Dala.Platform.State.delete(@name_key)

    {:noreply,
     socket
     |> Dala.Socket.assign(:items, [])
     |> Dala.Socket.assign(:last_name, "")
     |> Dala.Socket.assign(:status, "Cleared persisted items and last name.")}
  end

  def handle_event(:inc, _params, socket) do
    counter = socket.assigns.counter + 1
    Dala.Platform.State.put(@counter_key, counter)

    {:noreply,
     socket
     |> Dala.Socket.assign(:counter, counter)
     |> Dala.Socket.assign(:status, "Counter saved as #{counter}.")}
  end

  def handle_event(:dec, _params, socket) do
    counter = socket.assigns.counter - 1
    Dala.Platform.State.put(@counter_key, counter)

    {:noreply,
     socket
     |> Dala.Socket.assign(:counter, counter)
     |> Dala.Socket.assign(:status, "Counter saved as #{counter}.")}
  end

  def handle_event(:reset_counter, _params, socket) do
    Dala.Platform.State.delete(@counter_key)

    {:noreply,
     socket
     |> Dala.Socket.assign(:counter, 0)
     |> Dala.Socket.assign(:status, "Counter deleted (reset to default).")}
  end

  defp blank_to_dash(""), do: "-"
  defp blank_to_dash(nil), do: "-"
  defp blank_to_dash(value), do: value
end

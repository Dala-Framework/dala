defmodule SimpleApp.HomeScreen do
  @moduledoc """
  Home screen with counter and navigation to detail screen.
  """
  use Dala.Screen, event_delivery: :legacy

  def mount(_params, _session, socket) do
    {:ok, Dala.Socket.assign(socket, :count, 0)}
  end

  def render(assigns) do
    %{
      type: :scroll,
      props: %{background: :background},
      children: [
        %{
          type: :column,
          props: %{padding: 20, gap: 16, background: :background},
          children: [
            %{
              type: :column,
              props: %{gap: 4},
              children: [
                %{type: :text, props: %{text: "Simple App", text_size: :xl, font_weight: "bold", text_color: :on_surface}},
                %{type: :text, props: %{text: "A small counter demo with clean navigation.", text_size: :sm, text_color: :muted}}
              ]
            },
            %{
              type: :box,
              props: %{background: :surface, padding: 20, corner_radius: 18, border_color: :border, border_width: 1},
              children: [
                %{
                  type: :column,
                  props: %{gap: 10},
                  children: [
                    %{type: :text, props: %{text: "Counter", text_size: :xs, text_color: :muted}},
                    %{type: :text, props: %{text: "#{assigns.count}", text_size: :"4xl", font_weight: "bold", text_color: :on_surface}},
                    %{
                      type: :row,
                      props: %{gap: 10},
                      children: [
                        %{
                          type: :button,
                          props: %{text: "Increment", on_tap: :increment, background: :primary, text_color: :on_primary, padding: 14, corner_radius: 12, fill_width: true}
                        },
                        %{
                          type: :button,
                          props: %{text: "Open detail", on_tap: :navigate, background: :surface, text_color: :on_surface, border_color: :border, border_width: 1, padding: 14, corner_radius: 12, fill_width: true}
                        }
                      ]
                    }
                  ]
                }
              ]
            }
          ]
        }
      ]
    }
  end

  def handle_event(:increment, _params, socket) do
    new_count = socket.assigns.count + 1
    {:noreply, Dala.Socket.assign(socket, :count, new_count)}
  end

  def handle_event(:navigate, _params, socket) do
    {:noreply, Dala.Socket.push_screen(socket, SimpleApp.DetailScreen)}
  end
end

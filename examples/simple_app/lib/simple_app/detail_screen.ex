defmodule SimpleApp.DetailScreen do
  @moduledoc """
  Detail screen showing navigation with back button.
  """
  use Dala.Screen, event_delivery: :legacy

  def mount(_params, _session, socket) do
    {:ok, socket}
  end

  def render(_assigns) do
    %{
      type: :scroll,
      props: %{background: :background},
      children: [
        %{
          type: :column,
          props: %{padding: 20, gap: 16, background: :background},
          children: [
            %{
              type: :row,
              props: %{justify_content: :space_between, align_items: :center},
              children: [
                %{
                  type: :column,
                  props: %{gap: 4},
                  children: [
                    %{type: :text, props: %{text: "Details", text_size: :xl, font_weight: "bold", text_color: :on_surface}},
                    %{type: :text, props: %{text: "Navigation stack demo", text_size: :sm, text_color: :muted}}
                  ]
                },
                %{
                  type: :button,
                  props: %{text: "Back", on_tap: :go_back, background: :surface, text_color: :on_surface, border_color: :border, border_width: 1, padding: 10, corner_radius: 10}
                }
              ]
            },
            %{
              type: :box,
              props: %{background: :surface, padding: 20, corner_radius: 18, border_color: :border, border_width: 1},
              children: [
                %{
                  type: :column,
                  props: %{gap: 8},
                  children: [
                    %{type: :text, props: %{text: "You're on the detail screen", text_size: :lg, font_weight: "semibold", text_color: :on_surface}},
                    %{type: :text, props: %{text: "Use the back button to return to the counter.", text_size: :sm, text_color: :muted, line_height: 1.4}}
                  ]
                }
              ]
            }
          ]
        }
      ]
    }
  end

  def handle_event(:go_back, _params, socket) do
    {:noreply, Dala.Socket.pop_screen(socket)}
  end
end

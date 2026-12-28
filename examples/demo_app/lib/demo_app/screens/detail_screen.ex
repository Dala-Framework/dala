defmodule DemoApp.DetailScreen do
  @moduledoc """
  Detail screen demonstrating navigation stack with back button.
  """
  use Dala.Spark.Dsl

  attributes do
    attribute(:items, :list, default: ["Item A", "Item B", "Item C"])
    attribute(:selected, :string, default: nil)
  end

  screen name: :detail do
    scroll background: :background do
      column padding: 20, gap: 16 do
        row justify_content: :space_between, alignment: :center do
          column gap: 4 do
            text("Details", text_size: :xl, font_weight: "bold", text_color: :on_surface)
            text("A pushed screen in the navigation stack.", text_size: :sm, text_color: :muted)
          end
          button("Back", on_tap: :go_back, background: :surface, text_color: :on_surface, padding: 10, corner_radius: 10)
        end

        box padding: 16, background: :surface, corner_radius: 16, border_color: :border, border_width: 1 do
          column gap: 10 do
            text("Select an item", text_size: :sm, font_weight: "semibold", text_color: :on_surface)
            for item <- @items do
              button(item, on_tap: :select_item, background: :background, text_color: :on_surface, border_color: :border, border_width: 1, padding: 12, corner_radius: 10, fill_width: true)
            end
            text(
              text:
                compute(fn assigns ->
                  case assigns[:selected] do
                    nil -> "Tap an item to select it"
                    item -> "Selected: #{item}"
                  end
                end),
              text_size: :sm,
              text_color: :muted
            )
          end
        end
      end
    end
  end

  def handle_event(:select_item, %{"text" => item}, socket) do
    {:noreply, Dala.Socket.assign(socket, :selected, item)}
  end

  def handle_event(:go_back, _params, socket) do
    {:noreply, Dala.Socket.pop_screen(socket)}
  end
end

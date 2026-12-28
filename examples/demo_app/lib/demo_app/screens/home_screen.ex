defmodule DemoApp.HomeScreen do
  @moduledoc """
  Home screen with complex layout demonstrating various UI components.
  """
  use Dala.Spark.Dsl

  attributes do
    attribute(:count, :integer, default: 0)
    attribute(:show_detail, :boolean, default: false)
  end

  screen name: :home do
    scroll background: :background do
      column padding: 20, gap: 16 do
        column gap: 4 do
          text("Demo", text_size: :xl, font_weight: "bold", text_color: :on_surface)
          text("Layouts, counters, and navigation in one place.", text_size: :sm, text_color: :muted)
        end

        box padding: 20, background: :surface, corner_radius: 18, border_color: :border, border_width: 1 do
          column gap: 12 do
            text("Counter", text_size: :xs, text_color: :muted)
            text("@count", text_size: :"4xl", font_weight: "bold", text_color: :on_surface)

            row gap: 10, alignment: :center do
              button("-", on_tap: :decrement, background: :surface, text_color: :on_surface, border_color: :border, border_width: 1, padding: 12, corner_radius: 10, fill_width: true)
              button("+", on_tap: :increment, background: :primary, text_color: :on_primary, padding: 12, corner_radius: 10, fill_width: true)
            end
          end
        end

        column gap: 8 do
          text("Explore", text_size: :sm, font_weight: "semibold", text_color: :on_surface)
          button("Push detail screen", on_tap: :push_detail, background: :surface, text_color: :on_surface, border_color: :border, border_width: 1, padding: 14, corner_radius: 12, fill_width: true)
          button("Show modal", on_tap: :show_modal, background: :surface, text_color: :on_surface, border_color: :border, border_width: 1, padding: 14, corner_radius: 12, fill_width: true)
          button("Open forms screen", on_tap: :open_forms, background: :primary, text_color: :on_primary, padding: 14, corner_radius: 12, fill_width: true)
        end

        text("Use the tab bar below to switch between screens.", text_size: :xs, text_color: :muted)
      end
    end
  end

  def handle_event(:increment, _params, socket) do
    new_count = socket.assigns.count + 1
    {:noreply, Dala.Socket.assign(socket, :count, new_count)}
  end

  def handle_event(:decrement, _params, socket) do
    new_count = max(0, socket.assigns.count - 1)
    {:noreply, Dala.Socket.assign(socket, :count, new_count)}
  end

  def handle_event(:push_detail, _params, socket) do
    {:noreply, Dala.Socket.push_screen(socket, DemoApp.DetailScreen)}
  end

  def handle_event(:show_modal, _params, socket) do
    {:noreply, Dala.Socket.present_modal(socket, DemoApp.ModalScreen)}
  end

  def handle_event(:open_forms, _params, socket) do
    {:noreply, Dala.Socket.push_screen(socket, DemoApp.FormsScreen)}
  end
end

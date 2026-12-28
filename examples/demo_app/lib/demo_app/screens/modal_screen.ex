defmodule DemoApp.ModalScreen do
  @moduledoc """
  Modal screen demonstrating modal presentation.
  """
  use Dala.Spark.Dsl

  attributes do
    attribute(:message, :string, default: "This is a modal screen!")
  end

  screen name: :modal do
    box padding: 24, background: :background do
      box padding: 20, background: :surface, corner_radius: 20, border_color: :border, border_width: 1, alignment: :center do
        column gap: 12, alignment: :center do
          text("Modal", text_size: :xl, font_weight: "bold", text_color: :on_surface)
          text(@message, text_color: :on_surface)
          text("Modals appear on top of the current screen.", text_size: :sm, text_color: :muted)
          button("Close modal", on_tap: :close, background: :primary, text_color: :on_primary, padding: 14, corner_radius: 12, fill_width: true)
        end
      end
    end
  end

  def handle_event(:close, _params, socket) do
    {:noreply, Dala.Socket.dismiss_modal(socket)}
  end
end

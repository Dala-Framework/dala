defmodule VerifyApp.DiceScreen do
  @moduledoc "DSL dice screen for template verification."
  use Dala.Spark.Dsl, event_delivery: :legacy

  dala do
    attribute(:value, :integer, default: 1)
    attribute(:rolls, :integer, default: 0)

    screen name: :dice do
      scroll background: :background do
        column background: :background, padding: :space_lg, gap: :space_md do
          row justify_content: :space_between, align_items: :center do
            column gap: 2 do
              text("Dice", text_size: :xl, font_weight: "bold", text_color: :on_surface)
              text("Declarative DSL sample", text_size: :sm, text_color: :muted)
            end

            button("Back",
              on_tap: :back,
              background: :surface,
              text_color: :on_surface,
              padding: :space_sm,
              corner_radius: 10
            )
          end

          box background: :surface,
              padding: :space_lg,
              corner_radius: 20,
              border_color: :border,
              border_width: 1 do
            column gap: :space_sm do
              text("Current roll", text_size: :xs, text_color: :muted)

              text("Value: @value",
                text_size: :display,
                font_weight: "bold",
                text_color: :on_surface
              )

              text("Rolls: @rolls", text_size: :sm, text_color: :muted)
            end
          end

          button("Roll",
            on_tap: :roll,
            background: :primary,
            text_color: :on_primary,
            padding: :space_md,
            corner_radius: 12,
            fill_width: true
          )
        end
      end
    end
  end

  def handle_event(:roll, _params, socket) do
    {:noreply,
     Dala.Socket.assign(socket, value: Enum.random(1..6), rolls: socket.assigns.rolls + 1)}
  end

  def handle_event(:back, _params, socket), do: {:noreply, Dala.Socket.pop_screen(socket)}
end

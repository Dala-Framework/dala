defmodule VerifyApp.UiDetailScreen do
  @moduledoc "DSL detail screen used for navigation verification."
  use Dala.Spark.Dsl, event_delivery: :legacy

  dala do
    attribute(:title, :string, default: "Detail screen")

    screen name: :ui_detail do
      scroll background: :background do
        column background: :background, padding: :space_lg, gap: :space_md do
          row justify_content: :space_between, align_items: :center do
            column gap: 2 do
              text("Details", text_size: :xl, font_weight: "bold", text_color: :on_surface)
              text("Pushed from UI features", text_size: :sm, text_color: :muted)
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
              text("@title", text_size: :lg, font_weight: "semibold", text_color: :on_surface)

              text(
                "This screen confirms navigation and DSL rendering still work with the updated visual style.",
                text_size: :sm,
                text_color: :muted,
                line_height: 1.4
              )
            end
          end
        end
      end
    end
  end

  def handle_event(:back, _params, socket), do: {:noreply, Dala.Socket.pop_screen(socket)}
end

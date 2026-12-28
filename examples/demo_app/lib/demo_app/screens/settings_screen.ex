defmodule DemoApp.SettingsScreen do
  @moduledoc """
  Settings screen demonstrating switches, toggles, and layout options.
  """
  use Dala.Spark.Dsl

  attributes do
    attribute(:dark_mode, :boolean, default: false)
    attribute(:auto_update, :boolean, default: true)
    attribute(:analytics, :boolean, default: false)
    attribute(:cache_size, :string, default: "125 MB")
  end

  defui setting_row(label, value, event) do
    row spacing: 12, alignment: :center do
      text(label, fill_width: true, text_color: :on_surface)
      switch(value: value, on_toggle: event)
    end
  end

  screen name: :settings do
    scroll background: :background do
      column padding: 20, gap: 16 do
        column gap: 4 do
          text("Settings", text_size: :xl, font_weight: "bold", text_color: :on_surface)
          text("Configure your app preferences", text_size: :sm, text_color: :muted)
        end

        box padding: 16, background: :surface, corner_radius: 16, border_color: :border, border_width: 1 do
          column gap: 12 do
            text("General", font_weight: "semibold", text_size: :sm, text_color: :on_surface)
            setting_row("Dark Mode", @dark_mode, :toggle_dark_mode)
            setting_row("Auto Update", @auto_update, :toggle_auto_update)
          end
        end

        box padding: 16, background: :surface, corner_radius: 16, border_color: :border, border_width: 1 do
          column gap: 12 do
            text("Privacy", font_weight: "semibold", text_size: :sm, text_color: :on_surface)
            setting_row("Analytics", @analytics, :toggle_analytics)
          end
        end

        box padding: 16, background: :surface, corner_radius: 16, border_color: :border, border_width: 1 do
          column gap: 12 do
            text("Storage", font_weight: "semibold", text_size: :sm, text_color: :on_surface)
            row spacing: 12, alignment: :center do
              text("Cache Size", fill_width: true, text_color: :on_surface)
              text(@cache_size, text_color: :muted)
            end
            button("Clear cache", on_tap: :clear_cache, background: :surface, text_color: :on_surface, border_color: :border, border_width: 1, padding: 12, corner_radius: 10, fill_width: true)
          end
        end

        box padding: 16, background: :surface, corner_radius: 16, border_color: :border, border_width: 1 do
          column gap: 4 do
            text("Dala Demo App v0.1.0", text_size: :sm, text_color: :muted)
            text("Built with Dala framework", text_size: :sm, text_color: :muted)
          end
        end
      end
    end
  end

  def handle_event(:toggle_dark_mode, %{"value" => value}, socket) do
    {:noreply, Dala.Socket.assign(socket, :dark_mode, value)}
  end

  def handle_event(:toggle_auto_update, %{"value" => value}, socket) do
    {:noreply, Dala.Socket.assign(socket, :auto_update, value)}
  end

  def handle_event(:toggle_analytics, %{"value" => value}, socket) do
    {:noreply, Dala.Socket.assign(socket, :analytics, value)}
  end

  def handle_event(:clear_cache, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, :cache_size, "0 MB")}
  end
end

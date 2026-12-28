defmodule DemoApp.ProfileScreen do
  @moduledoc """
  Profile screen demonstrating form inputs and image display.
  """
  use Dala.Spark.Dsl

  attributes do
    attribute(:name, :string, default: "John Doe")
    attribute(:email, :string, default: "john@example.com")
    attribute(:notifications, :boolean, default: true)
    attribute(:volume, :integer, default: 50)
  end

  screen name: :profile do
    scroll background: :background do
      column padding: 20, gap: 16 do
        column gap: 4 do
          text("Profile", text_size: :xl, font_weight: "bold", text_color: :on_surface)
          text("Manage your account and preferences", text_size: :sm, text_color: :muted)
        end

        box padding: 20, background: :surface, corner_radius: 16, border_color: :border, border_width: 1 do
          column gap: 12, alignment: :center do
            box width: 88, height: 88, corner_radius: 44, background: :primary, alignment: :center do
              text("JD", text_color: :on_primary, font_weight: "bold", text_size: :lg)
            end
            text(@name, text_size: :lg, font_weight: "semibold", text_color: :on_surface)
            text(@email, text_size: :sm, text_color: :muted)
          end
        end

        box padding: 16, background: :surface, corner_radius: 16, border_color: :border, border_width: 1 do
          column gap: 12 do
            text("Account", font_weight: "semibold", text_size: :sm, text_color: :on_surface)
            text("Name", text_color: :on_surface)
            text_field(text: @name, placeholder: "Enter name", on_change: :update_name)
            text("Email", text_color: :on_surface)
            text_field(text: @email, placeholder: "Enter email", keyboard_type: :email, on_change: :update_email)
          end
        end

        box padding: 16, background: :surface, corner_radius: 16, border_color: :border, border_width: 1 do
          column gap: 12 do
            text("Preferences", font_weight: "semibold", text_size: :sm, text_color: :on_surface)
            row spacing: 12, alignment: :center do
              text("Push notifications", fill_width: true, text_color: :on_surface)
              toggle(value: @notifications, on_change: :toggle_notifications)
            end
            text("Volume: @volume%", text_color: :on_surface)
            slider(value: @volume, min_value: 0, max_value: 100, on_change: :update_volume)
          end
        end
      end
    end
  end

  def handle_event(:update_name, %{"value" => name}, socket) do
    {:noreply, Dala.Socket.assign(socket, :name, name)}
  end

  def handle_event(:update_email, %{"value" => email}, socket) do
    {:noreply, Dala.Socket.assign(socket, :email, email)}
  end

  def handle_event(:toggle_notifications, %{"value" => value}, socket) do
    {:noreply, Dala.Socket.assign(socket, :notifications, value)}
  end

  def handle_event(:update_volume, %{"value" => volume}, socket) do
    {:noreply, Dala.Socket.assign(socket, :volume, volume)}
  end
end

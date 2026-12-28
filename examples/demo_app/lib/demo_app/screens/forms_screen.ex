defmodule DemoApp.FormsScreen do
  @moduledoc """
  Forms screen demonstrating various input components and validation.
  """
  use Dala.Spark.Dsl

  attributes do
    attribute(:username, :string, default: "")
    attribute(:password, :string, default: "")
    attribute(:bio, :string, default: "")
    attribute(:age, :integer, default: 25)
    attribute(:agree_terms, :boolean, default: false)
    attribute(:errors, :map, default: %{})
  end

  screen name: :forms do
    scroll background: :background do
      column padding: 20, gap: 16 do
        column gap: 4 do
          text("Registration", text_size: :xl, font_weight: "bold", text_color: :on_surface)
          text("Fill out the form below", text_size: :sm, text_color: :muted)
        end

        box padding: 16, background: :surface, corner_radius: 16, border_color: :border, border_width: 1 do
          column gap: 12 do
            text("Username", font_weight: "semibold", text_color: :on_surface)
            text_field(text: @username, placeholder: "Enter username", on_change: :update_username)

            text("Password", font_weight: "semibold", text_color: :on_surface)
            text_field(text: @password, placeholder: "Enter password", secure: true, on_change: :update_password)

            text("Age: @age", font_weight: "semibold", text_color: :on_surface)
            slider(value: @age, min_value: 18, max_value: 100, on_change: :update_age)

            text("Bio", font_weight: "semibold", text_color: :on_surface)
            text_field(text: @bio, placeholder: "Tell us about yourself", max_lines: 4, on_change: :update_bio)

            row spacing: 12, alignment: :center do
              toggle(value: @agree_terms, on_change: :toggle_terms)
              text("I agree to the terms and conditions", text_color: :on_surface)
            end
          end
        end

        if compute(fn assigns -> map_size(assigns[:errors] || %{}) > 0 end) do
          box padding: 12, background: :surface, corner_radius: 12, border_color: :border, border_width: 1 do
            text(
              text: compute(fn assigns -> assigns[:errors] |> Map.values() |> Enum.join(" • ") end),
              text_color: "#ef4444",
              text_size: :sm
            )
          end
        end

        button("Submit", on_tap: :submit, background: :primary, text_color: :on_primary, padding: 14, corner_radius: 12, fill_width: true)
      end
    end
  end

  def handle_event(:update_username, %{"value" => value}, socket) do
    {:noreply, Dala.Socket.assign(socket, :username, value)}
  end

  def handle_event(:update_password, %{"value" => value}, socket) do
    {:noreply, Dala.Socket.assign(socket, :password, value)}
  end

  def handle_event(:update_age, %{"value" => value}, socket) do
    {:noreply, Dala.Socket.assign(socket, :age, value)}
  end

  def handle_event(:update_bio, %{"value" => value}, socket) do
    {:noreply, Dala.Socket.assign(socket, :bio, value)}
  end

  def handle_event(:toggle_terms, %{"value" => value}, socket) do
    {:noreply, Dala.Socket.assign(socket, :agree_terms, value)}
  end

  def handle_event(:submit, _params, socket) do
    errors = validate_form(socket.assigns)

    if map_size(errors) == 0 do
      {:noreply, Dala.Socket.assign(socket, :errors, %{})}
    else
      {:noreply, Dala.Socket.assign(socket, :errors, errors)}
    end
  end

  defp validate_form(assigns) do
    errors = %{}

    errors =
      if assigns.username == "" do
        Map.put(errors, :username, "Username is required")
      else
        errors
      end

    errors =
      if assigns.password == "" do
        Map.put(errors, :password, "Password is required")
      else
        errors
      end

    errors =
      if not assigns.agree_terms do
        Map.put(errors, :terms, "You must agree to terms")
      else
        errors
      end

    errors
  end
end

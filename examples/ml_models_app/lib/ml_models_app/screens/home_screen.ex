defmodule MlModelsApp.HomeScreen do
  @moduledoc """
  Home screen showing model status, download controls, and navigation.
  """
  use Dala.Spark.Dsl

  attributes do
    attribute(:downloading, :atom, default: nil)
    attribute(:download_status, :map, default: %{})
    attribute(:ml_status, :map, default: %{})
    attribute(:error, :string, default: nil)
  end

  screen name: :home do
    scroll background: :background do
      column padding: 20, gap: 16 do
        column gap: 4 do
          text("ML Models Demo", text_size: :xl, font_weight: "bold", text_color: :on_surface)
          text("ONNX Runtime inference on device", text_size: :sm, text_color: :muted)
        end

        box padding: 16, background: :surface, corner_radius: 18, border_color: :border, border_width: 1 do
          column gap: 12 do
            text("Models", text_size: :sm, font_weight: "semibold", text_color: :on_surface)

            row gap: :space_sm, alignment: :center do
              text("Sentiment Analysis (DistilBERT)", fill_width: true, text_color: :on_surface)
              text("Cached", text_size: :sm, text_color: :muted)
            end

            if compute(fn assigns -> assigns[:downloading] == nil end) do
              button("Download sentiment model", on_tap: :download_sentiment, fill_width: true, background: :surface, text_color: :on_surface, border_color: :border, border_width: 1, padding: 12, corner_radius: 10)
            end

            row gap: :space_sm, alignment: :center do
              text("Object Detection (YOLOS-tiny)", fill_width: true, text_color: :on_surface)
              text("Cached", text_size: :sm, text_color: :muted)
            end

            if compute(fn assigns -> assigns[:downloading] == nil end) do
              button("Download detection model", on_tap: :download_detection, fill_width: true, background: :surface, text_color: :on_surface, border_color: :border, border_width: 1, padding: 12, corner_radius: 10)
            end

            if compute(fn assigns -> assigns[:downloading] != nil end) do
              row gap: :space_sm do
                activity_indicator()
                text(
                  text:
                    compute(fn assigns ->
                      name =
                        case assigns[:downloading] do
                          :sentiment -> "Sentiment Analysis"
                          :detection -> "Object Detection"
                          _ -> "Unknown"
                        end

                      "Downloading #{name}..."
                    end),
                  text_color: :muted
                )
              end
            end

            if compute(fn assigns -> assigns[:error] != nil end) do
              text(text: compute(fn assigns -> "Error: #{assigns[:error]}" end), text_color: "#ef4444")
            end
          end
        end

        box padding: 16, background: :surface, corner_radius: 18, border_color: :border, border_width: 1 do
          column gap: 10 do
            text("Screens", text_size: :sm, font_weight: "semibold", text_color: :on_surface)
            button("Sentiment analysis →", on_tap: :go_sentiment, fill_width: true, background: :primary, text_color: :on_primary, padding: 14, corner_radius: 12)
            button("Object detection →", on_tap: :go_detection, fill_width: true, background: :surface, text_color: :on_surface, border_color: :border, border_width: 1, padding: 14, corner_radius: 12)
          end
        end

        box padding: 16, background: :surface, corner_radius: 18, border_color: :border, border_width: 1 do
          column gap: 8 do
            text("Backend info", text_size: :sm, font_weight: "semibold", text_color: :on_surface)
            text(text: compute(fn assigns -> "Platform: #{(assigns[:ml_status] || %{})[:platform] || "unknown"}" end), text_size: :sm, text_color: :muted)
            text(text: compute(fn assigns -> "Backend: #{inspect((assigns[:ml_status] || %{})[:backend])}" end), text_size: :sm, text_color: :muted)
            text(text: compute(fn assigns -> "ONNX available: #{(assigns[:ml_status] || %{})[:onnx_available] || false}" end), text_size: :sm, text_color: :muted)
          end
        end
      end
    end
  end

  def mount(_params, _session, socket) do
    socket =
      socket
      |> Dala.Socket.assign(:ml_status, Dala.ML.status())
      |> Dala.Socket.assign(:download_status, %{
        sentiment: MlModelsApp.OnnxRuntime.cached?(:sentiment),
        detection: MlModelsApp.OnnxRuntime.cached?(:detection)
      })

    {:ok, socket}
  end

  def handle_event(:download_sentiment, _params, socket) do
    socket = socket |> Dala.Socket.assign(:downloading, :sentiment) |> Dala.Socket.assign(:error, nil)
    me = self()
    Task.start(fn -> send(me, {:download_complete, :sentiment, MlModelsApp.OnnxRuntime.download(:sentiment)}) end)
    {:noreply, socket}
  end

  def handle_event(:download_detection, _params, socket) do
    socket = socket |> Dala.Socket.assign(:downloading, :detection) |> Dala.Socket.assign(:error, nil)
    me = self()
    Task.start(fn -> send(me, {:download_complete, :detection, MlModelsApp.OnnxRuntime.download(:detection)}) end)
    {:noreply, socket}
  end

  def handle_event(:go_sentiment, _params, socket) do
    {:noreply, Dala.Socket.push_screen(socket, MlModelsApp.SentimentScreen)}
  end

  def handle_event(:go_detection, _params, socket) do
    {:noreply, Dala.Socket.push_screen(socket, MlModelsApp.DetectionScreen)}
  end

  def handle_info({:download_complete, model_key, result}, socket) do
    is_cached = match?({:ok, _}, result)

    socket =
      socket
      |> Dala.Socket.assign(:downloading, nil)
      |> Dala.Socket.assign(:download_status, Map.put(socket.assigns.download_status, model_key, is_cached))
      |> Dala.Socket.assign(:error, case result do
        {:ok, _} -> nil
        {:error, reason} -> reason
      end)

    {:noreply, socket}
  end
end

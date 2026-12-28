defmodule MLApp.HomeScreen do
  @moduledoc """
  Home screen for ML App demonstrating Dala ML capabilities.
  """
  use Dala.Screen, event_delivery: :legacy

  def mount(_params, _session, socket) do
    socket =
      socket
      |> Dala.Socket.assign(:detections, [])
      |> Dala.Socket.assign(:is_detecting, false)
      |> Dala.Socket.assign(:backend, detect_backend())
      |> Dala.Socket.assign(:benchmark, nil)
      |> Dala.Socket.assign(:ml_status, Dala.ML.status())

    {:ok, socket}
  end

  def render(assigns) do
    %{
      type: :scroll,
      props: %{background: :background},
      children: [
        %{
          type: :column,
          props: %{padding: 20, gap: 16, background: :background},
          children:
            [
              %{
                type: :column,
                props: %{gap: 4},
                children: [
                  %{type: :text, props: %{text: "ML Demo", text_size: :xl, font_weight: "bold", text_color: :on_surface}},
                  %{type: :text, props: %{text: "On-device inference with Dala ML", text_size: :sm, text_color: :muted}}
                ]
              },
              %{
                type: :box,
                props: %{background: :surface, padding: 16, corner_radius: 18, border_color: :border, border_width: 1},
                children: [
                  %{
                    type: :column,
                    props: %{gap: 8},
                    children: [
                      %{type: :text, props: %{text: "Runtime", text_size: :sm, font_weight: "semibold", text_color: :on_surface}},
                      %{type: :text, props: %{text: "Backend: #{assigns.backend}", text_size: :sm, text_color: :muted}},
                      %{type: :text, props: %{text: "Platform: #{assigns.ml_status.platform}", text_size: :sm, text_color: :muted}}
                    ]
                  }
                ]
              },
              %{
                type: :box,
                props: %{background: :surface, padding: 16, corner_radius: 18, border_color: :border, border_width: 1},
                children: [
                  %{
                    type: :column,
                    props: %{gap: 10},
                    children:
                      [
                        %{type: :text, props: %{text: "Benchmark", text_size: :sm, font_weight: "semibold", text_color: :on_surface}},
                        %{
                          type: :button,
                          props: %{text: "Run benchmark", on_tap: :benchmark, background: :surface, text_color: :on_surface, border_color: :border, border_width: 1, padding: 14, corner_radius: 12, fill_width: true}
                        }
                      ] ++ maybe_benchmark_result(assigns.benchmark)
                  }
                ]
              },
              %{
                type: :box,
                props: %{background: :surface, padding: 16, corner_radius: 18, border_color: :border, border_width: 1},
                children: [
                  %{
                    type: :column,
                    props: %{gap: 10},
                    children:
                      [
                        %{type: :text, props: %{text: "Detections", text_size: :sm, font_weight: "semibold", text_color: :on_surface}},
                        %{
                          type: :button,
                          props: %{text: "Run detection", on_tap: :detect, background: :primary, text_color: :on_primary, padding: 14, corner_radius: 12, fill_width: true}
                        }
                      ] ++ render_detections(assigns.detections)
                  }
                ]
              }
            ]
        }
      ]
    }
  end

  defp maybe_benchmark_result(nil), do: []

  defp maybe_benchmark_result(benchmark) do
    [
      %{
        type: :text,
        props: %{
          text: "Benchmark: #{benchmark.time_ms}ms (#{benchmark.gflops} GFLOPS)",
          text_size: :sm,
          text_color: :muted
        }
      }
    ]
  end

  defp render_detections([]) do
    [%{type: :text, props: %{text: "No detections yet.", text_size: :sm, text_color: :muted}}]
  end

  defp render_detections(detections) do
    Enum.map(detections, fn %{label: label, confidence: conf} ->
      %{
        type: :text,
        props: %{text: "#{label} (#{Float.round(conf * 100, 1)}%)", text_size: :sm, text_color: :on_surface}
      }
    end)
  end

  def handle_event(:benchmark, _params, socket) do
    result = Dala.ML.benchmark(size: 100, iterations: 10)
    {:noreply, Dala.Socket.assign(socket, :benchmark, result)}
  end

  def handle_event(:detect, _params, socket) do
    socket = Dala.Socket.assign(socket, :is_detecting, true)
    detections = simulate_yolo_detection()

    socket =
      socket
      |> Dala.Socket.assign(:detections, detections)
      |> Dala.Socket.assign(:is_detecting, false)

    {:noreply, socket}
  end

  defp simulate_yolo_detection do
    [
      %{label: "person", confidence: 0.92},
      %{label: "car", confidence: 0.87},
      %{label: "traffic light", confidence: 0.76},
      %{label: "bicycle", confidence: 0.65}
    ]
  end

  defp detect_backend do
    status = Dala.ML.status()

    cond do
      status.emlx_available -> "EMLX (Metal GPU)"
      status.coreml_available -> "CoreML (Neural Engine)"
      true -> "Nx (CPU)"
    end
  end
end

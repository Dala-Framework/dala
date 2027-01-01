defmodule MlTrainingApp.HomeScreen do
  @moduledoc """
  Demonstrates full on-device ML pipe: train -> save -> load -> infer.
  """
  use Dala.Screen, event_delivery: :legacy

  @epochs 8
  @batch_size 16

  def render(assigns) do
    assigns =
      Map.merge(
        %{
          graph: nil,
          params: nil,
          train_data: nil,
          status: "Initializing...",
          training: false,
          epoch: 0,
          loss: nil,
          metrics: nil,
          weights_path: "",
          saved: false,
          input_x1: 0.5,
          input_x2: 0.2,
          prediction: nil,
          expected: nil
        },
        assigns
      )

    %{
      type: :scroll,
      props: %{background: :background},
      children: [
        %{
          type: :column,
          props: %{padding: 20, gap: 14, background: :background},
          children: [
            title_block(),
            status_card(assigns),
            training_card(assigns),
            weights_card(assigns),
            inference_card(assigns)
          ]
        }
      ]
    }
  end

  defp title_block do
    %{
      type: :column,
      props: %{gap: 4},
      children: [
        %{type: :text, props: %{text: "ML Training Pipeline", text_size: :xl, font_weight: "bold", text_color: :on_surface}},
        %{type: :text, props: %{text: "Train on-device, save/load weights, run inference", text_size: :sm, text_color: :muted}}
      ]
    }
  end

  defp status_card(assigns) do
    loss_text =
      case assigns.loss do
        nil -> "not trained"
        loss -> format_number(loss)
      end

    %{
      type: :box,
      props: %{background: :surface, padding: 16, corner_radius: 18, border_color: :border, border_width: 1},
      children: [
        %{
          type: :column,
          props: %{gap: 8},
          children: [
            %{type: :text, props: %{text: "Status", text_size: :sm, font_weight: "semibold", text_color: :on_surface}},
            %{type: :text, props: %{text: assigns.status, text_size: :sm, text_color: :muted}},
            %{type: :text, props: %{text: "Epoch: #{assigns.epoch}/#{@epochs}  Loss: #{loss_text}", text_size: :sm, text_color: :muted}},
            %{type: :text, props: %{text: "Weights file: #{assigns.weights_path}", text_size: :xs, text_color: :muted}}
          ]
        }
      ]
    }
  end

  defp training_card(assigns) do
    train_label = if assigns.training, do: "Training...", else: "Train model"

    %{
      type: :box,
      props: %{background: :surface, padding: 16, corner_radius: 18, border_color: :border, border_width: 1},
      children: [
        %{
          type: :column,
          props: %{gap: 10},
          children: [
            %{type: :text, props: %{text: "1. Train (synthetic data)", text_size: :sm, font_weight: "semibold", text_color: :on_surface}},
            %{
              type: :text,
              props: %{
                text: "Samples: 64  Inputs: [x1, x2]  Target: 2*x1 - 0.5*x2 + 0.1",
                text_size: :sm,
                text_color: :muted
              }
            },
            %{
              type: :button,
              props: %{
                text: train_label,
                on_tap: :train,
                background: :primary,
                text_color: :on_primary,
                padding: 14,
                corner_radius: 12,
                fill_width: true
              }
            }
          ]
        }
      ]
    }
  end

  defp weights_card(_assigns) do
    %{
      type: :box,
      props: %{background: :surface, padding: 16, corner_radius: 18, border_color: :border, border_width: 1},
      children: [
        %{
          type: :column,
          props: %{gap: 10},
          children: [
            %{type: :text, props: %{text: "2. Save / Load weights", text_size: :sm, font_weight: "semibold", text_color: :on_surface}},
            %{
              type: :row,
              props: %{gap: 10},
              children: [
                %{
                  type: :button,
                  props: %{
                    text: "Save weights",
                    on_tap: :save_weights,
                    background: :surface,
                    text_color: :on_surface,
                    border_color: :border,
                    border_width: 1,
                    padding: 14,
                    corner_radius: 12
                  }
                },
                %{
                  type: :button,
                  props: %{
                    text: "Load weights",
                    on_tap: :load_weights,
                    background: :surface,
                    text_color: :on_surface,
                    border_color: :border,
                    border_width: 1,
                    padding: 14,
                    corner_radius: 12
                  }
                }
              ]
            }
          ]
        }
      ]
    }
  end

  defp inference_card(assigns) do
    prediction_text =
      case assigns.prediction do
        nil -> "no prediction yet"
        value -> format_number(value)
      end

    expected_text =
      case assigns.expected do
        nil -> "-"
        value -> format_number(value)
      end

    %{
      type: :box,
      props: %{background: :surface, padding: 16, corner_radius: 18, border_color: :border, border_width: 1},
      children: [
        %{
          type: :column,
          props: %{gap: 10},
          children: [
            %{type: :text, props: %{text: "3. Inference", text_size: :sm, font_weight: "semibold", text_color: :on_surface}},
            %{type: :text, props: %{text: "x1: #{format_number(assigns.input_x1)}  x2: #{format_number(assigns.input_x2)}", text_size: :sm, text_color: :muted}},
            %{
              type: :row,
              props: %{gap: 10},
              children: [
                %{type: :button, props: %{text: "x1 -0.1", on_tap: :dec_x1, background: :surface, text_color: :on_surface, border_color: :border, border_width: 1, padding: 10, corner_radius: 10}},
                %{type: :button, props: %{text: "x1 +0.1", on_tap: :inc_x1, background: :surface, text_color: :on_surface, border_color: :border, border_width: 1, padding: 10, corner_radius: 10}},
                %{type: :button, props: %{text: "x2 -0.1", on_tap: :dec_x2, background: :surface, text_color: :on_surface, border_color: :border, border_width: 1, padding: 10, corner_radius: 10}},
                %{type: :button, props: %{text: "x2 +0.1", on_tap: :inc_x2, background: :surface, text_color: :on_surface, border_color: :border, border_width: 1, padding: 10, corner_radius: 10}}
              ]
            },
            %{
              type: :button,
              props: %{
                text: "Run inference",
                on_tap: :predict,
                background: :primary,
                text_color: :on_primary,
                padding: 14,
                corner_radius: 12,
                fill_width: true
              }
            },
            %{type: :text, props: %{text: "Prediction: #{prediction_text}", text_size: :sm, text_color: :on_surface}},
            %{type: :text, props: %{text: "Expected: #{expected_text}", text_size: :sm, text_color: :muted}}
          ]
        }
      ]
    }
  end

  # --- Events ---

  def handle_event(:train, _params, socket) do
    if socket.assigns.training do
      {:noreply, socket}
    else
      parent = self()
      graph = socket.assigns.graph
      data = socket.assigns.train_data

      Task.start(fn ->
        result =
          Dala.ML.Training.train(graph, data,
            epochs: @epochs,
            batch_size: @batch_size,
            learning_rate: 0.01,
            task: :regression,
            progress: fn epoch, metrics ->
              send(parent, {:train_progress, epoch, metrics})
              :ok
            end
          )

        send(parent, {:train_done, result})
      end)

      {:noreply,
       socket
       |> Dala.Socket.assign(:training, true)
       |> Dala.Socket.assign(:status, "Training on synthetic data...")
       |> Dala.Socket.assign(:epoch, 0)}
    end
  end

  def handle_event(:save_weights, _params, socket) do
    case socket.assigns.params do
      nil ->
        {:noreply, Dala.Socket.assign(socket, :status, "No trained params to save yet.")}

      {_graph, params} ->
        path = socket.assigns.weights_path
        File.mkdir_p!(Path.dirname(path))

        case Dala.ML.Training.save_params(params, path) do
          :ok ->
            {:noreply,
             socket
             |> Dala.Socket.assign(:saved, true)
             |> Dala.Socket.assign(:status, "Weights saved to #{path}")}

          {:error, reason} ->
            {:noreply, Dala.Socket.assign(socket, :status, "Save failed: #{inspect(reason)}")}
        end

      params ->
        path = socket.assigns.weights_path
        File.mkdir_p!(Path.dirname(path))

        case Dala.ML.Training.save_params(params, path) do
          :ok ->
            {:noreply,
             socket
             |> Dala.Socket.assign(:saved, true)
             |> Dala.Socket.assign(:status, "Weights saved to #{path}")}

          {:error, reason} ->
            {:noreply, Dala.Socket.assign(socket, :status, "Save failed: #{inspect(reason)}")}
        end
    end
  end

  def handle_event(:load_weights, _params, socket) do
    path = socket.assigns.weights_path

    case Dala.ML.Training.load_params(path) do
      {:ok, params} ->
        {:noreply,
         socket
         |> Dala.Socket.assign(:params, {socket.assigns.graph, params})
         |> Dala.Socket.assign(:status, "Weights loaded from #{path}")}

      {:error, reason} ->
        {:noreply, Dala.Socket.assign(socket, :status, "Load failed: #{inspect(reason)}")}
    end
  end

  def handle_event(:predict, _params, socket) do
    case socket.assigns.params do
      nil ->
        {:noreply, Dala.Socket.assign(socket, :status, "Train or load weights before inference.")}

      {graph, params} ->
        x1 = socket.assigns.input_x1
        x2 = socket.assigns.input_x2
        input = Nx.tensor([[x1, x2]])

        try do
          pred =
            graph
            |> Axon.predict(params, input)
            |> Nx.squeeze()
            |> Nx.to_number()

          expected = target_fn(x1, x2)

          {:noreply,
           socket
           |> Dala.Socket.assign(:prediction, pred)
           |> Dala.Socket.assign(:expected, expected)
           |> Dala.Socket.assign(:status, "Inference complete.")}
        rescue
          e ->
            {:noreply, Dala.Socket.assign(socket, :status, "Inference failed: #{Exception.message(e)}")}
        end
    end
  end

  def handle_event(:inc_x1, _, socket), do: {:noreply, Dala.Socket.assign(socket, :input_x1, clamp(socket.assigns.input_x1 + 0.1))}
  def handle_event(:dec_x1, _, socket), do: {:noreply, Dala.Socket.assign(socket, :input_x1, clamp(socket.assigns.input_x1 - 0.1))}
  def handle_event(:inc_x2, _, socket), do: {:noreply, Dala.Socket.assign(socket, :input_x2, clamp(socket.assigns.input_x2 + 0.1))}
  def handle_event(:dec_x2, _, socket), do: {:noreply, Dala.Socket.assign(socket, :input_x2, clamp(socket.assigns.input_x2 - 0.1))}

  # --- Async messages ---

  def handle_info(:__init__, socket) do
    {inputs, targets} = synthetic_dataset()
    graph = build_model()

    {:noreply,
     socket
     |> Dala.Socket.assign(:graph, graph)
     |> Dala.Socket.assign(:params, nil)
     |> Dala.Socket.assign(:train_data, {inputs, targets})
     |> Dala.Socket.assign(:status, "Ready. Synthetic dataset: y = 2*x1 - 0.5*x2 + 0.1")
     |> Dala.Socket.assign(:training, false)
     |> Dala.Socket.assign(:epoch, 0)
     |> Dala.Socket.assign(:loss, nil)
     |> Dala.Socket.assign(:metrics, nil)
     |> Dala.Socket.assign(:weights_path, weights_path())
     |> Dala.Socket.assign(:saved, false)
     |> Dala.Socket.assign(:input_x1, 0.5)
     |> Dala.Socket.assign(:input_x2, 0.2)
     |> Dala.Socket.assign(:prediction, nil)
     |> Dala.Socket.assign(:expected, nil)}
  end

  def handle_info({:train_progress, epoch, metrics}, socket) do
    loss = metrics[:loss] || metrics["loss"]

    {:noreply,
     socket
     |> Dala.Socket.assign(:epoch, epoch)
     |> Dala.Socket.assign(:loss, loss)
     |> Dala.Socket.assign(:metrics, metrics)
     |> Dala.Socket.assign(:status, "Training... epoch #{epoch}/#{@epochs}")}
  end

  def handle_info({:train_done, {:ok, result}}, socket) do
    {graph, params} = normalize_trained_model(result.model, socket.assigns.graph)
    final_loss = result.metrics[:loss] || result.metrics["loss"]

    {:noreply,
     socket
     |> Dala.Socket.assign(:training, false)
     |> Dala.Socket.assign(:params, {graph, params})
     |> Dala.Socket.assign(:graph, graph)
     |> Dala.Socket.assign(:metrics, result.metrics)
     |> Dala.Socket.assign(:loss, final_loss)
     |> Dala.Socket.assign(:status, "Training complete. You can save weights or run inference.")}
  end

  def handle_info({:train_done, {:error, reason}}, socket) do
    {:noreply,
     socket
     |> Dala.Socket.assign(:training, false)
     |> Dala.Socket.assign(:status, "Training failed: #{inspect(reason)}")}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  # --- Helpers ---

  defp build_model do
    Axon.input("input", shape: {nil, 2})
    |> Axon.dense(8, activation: :relu)
    |> Axon.dense(1)
  end

  defp synthetic_dataset do
    key = Nx.Random.key(42)
    {x1, key} = Nx.Random.uniform(key, -1.0, 1.0, shape: {64, 1})
    {x2, _key} = Nx.Random.uniform(key, -1.0, 1.0, shape: {64, 1})
    inputs = Nx.concatenate([x1, x2], axis: 1)
    targets = Nx.add(Nx.subtract(Nx.multiply(x1, 2.0), Nx.multiply(x2, 0.5)), 0.1)
    {inputs, targets}
  end

  defp target_fn(x1, x2), do: 2.0 * x1 - 0.5 * x2 + 0.1

  defp weights_path do
    dir =
      cond do
        Code.ensure_loaded?(Dala.Storage) and function_exported?(Dala.Storage, :dir, 1) ->
          try do
            Dala.Storage.dir(:documents)
          rescue
            _ -> fallback_dir()
          end

        true ->
          fallback_dir()
      end

    Path.join(dir, "ml_training_weights.nx")
  end

  defp fallback_dir do
    dir =
      System.get_env("DALA_DATA_DIR") ||
        Path.join(System.tmp_dir!(), "dala_ml_training_app")

    File.mkdir_p!(dir)
    dir
  end

  defp normalize_trained_model({graph, params}, _fallback_graph), do: {graph, params}
  defp normalize_trained_model(%{model_state: params, model: graph}, _fallback_graph), do: {graph, params}
  defp normalize_trained_model(params, fallback_graph), do: {fallback_graph, params}

  defp format_number(value) when is_float(value), do: :erlang.float_to_binary(value, decimals: 4)
  defp format_number(value) when is_integer(value), do: Integer.to_string(value)

  defp format_number(value) when is_binary(value) do
    case Float.parse(value) do
      {parsed, _} -> format_number(parsed)
      :error -> value
    end
  end

  defp format_number(value), do: inspect(value)

  defp clamp(value) when value < -1.0, do: -1.0
  defp clamp(value) when value > 1.0, do: 1.0
  defp clamp(value), do: Float.round(value * 1.0, 2)
end

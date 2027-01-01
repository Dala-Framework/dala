defmodule StocksDashboardApp.HomeScreen do
  @moduledoc """
  Simulated stocks dashboard with config defaults + runtime controls.
  """
  use Dala.Screen, event_delivery: :legacy

  @config_key :stocks_dashboard_config
  @min_stocks 1
  @max_stocks 20
  @min_interval 250
  @max_interval 10_000
  @interval_step 250

  def render(assigns) do
    assigns =
      Map.merge(
        %{
          default_stock_count: 5,
          default_update_interval_ms: 1000,
          stock_count: 5,
          update_interval_ms: 1000,
          stocks: [],
          running: true,
          tick_ref: 0,
          last_tick_at: nil,
          status: "Loading..."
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
            header(),
            config_card(assigns),
            controls_card(assigns),
            stocks_card(assigns)
          ]
        }
      ]
    }
  end

  defp header do
    %{
      type: :column,
      props: %{gap: 4},
      children: [
        %{type: :text, props: %{text: "Stocks Dashboard", text_size: :xl, font_weight: "bold", text_color: :on_surface}},
        %{type: :text, props: %{text: "Simulated prices • configurable count & interval", text_size: :sm, text_color: :muted}}
      ]
    }
  end

  defp config_card(assigns) do
    %{
      type: :box,
      props: %{background: :surface, padding: 16, corner_radius: 18, border_color: :border, border_width: 1},
      children: [
        %{
          type: :column,
          props: %{gap: 8},
          children: [
            %{type: :text, props: %{text: "Configuration", text_size: :sm, font_weight: "semibold", text_color: :on_surface}},
            %{type: :text, props: %{text: "Defaults (config): #{assigns.default_stock_count} stocks / #{assigns.default_update_interval_ms} ms", text_size: :sm, text_color: :muted}},
            %{type: :text, props: %{text: "Runtime (active): #{assigns.stock_count} stocks / #{assigns.update_interval_ms} ms", text_size: :sm, text_color: :on_surface}},
            %{type: :text, props: %{text: "Status: #{assigns.status}", text_size: :sm, text_color: :muted}},
            %{type: :text, props: %{text: "Last tick: #{assigns.last_tick_at || "-"}", text_size: :xs, text_color: :muted}}
          ]
        }
      ]
    }
  end

  defp controls_card(assigns) do
    run_label = if assigns.running, do: "Pause updates", else: "Resume updates"

    %{
      type: :box,
      props: %{background: :surface, padding: 16, corner_radius: 18, border_color: :border, border_width: 1},
      children: [
        %{
          type: :column,
          props: %{gap: 10},
          children: [
            %{type: :text, props: %{text: "Runtime controls", text_size: :sm, font_weight: "semibold", text_color: :on_surface}},
            %{type: :text, props: %{text: "Stock count", text_size: :sm, text_color: :muted}},
            %{
              type: :row,
              props: %{gap: 10},
              children: [
                control_button("-1", :dec_count),
                control_button("+1", :inc_count),
                control_button("Reset count", :reset_count)
              ]
            },
            %{type: :text, props: %{text: "Update interval (ms)", text_size: :sm, text_color: :muted}},
            %{
              type: :row,
              props: %{gap: 10},
              children: [
                control_button("-250", :dec_interval),
                control_button("+250", :inc_interval),
                control_button("Reset interval", :reset_interval)
              ]
            },
            %{
              type: :row,
              props: %{gap: 10},
              children: [
                control_button(run_label, :toggle_running),
                control_button("Apply + save config", :save_config)
              ]
            }
          ]
        }
      ]
    }
  end

  defp stocks_card(assigns) do
    rows = Enum.map(assigns.stocks, &stock_row/1)

    %{
      type: :box,
      props: %{background: :surface, padding: 16, corner_radius: 18, border_color: :border, border_width: 1},
      children: [
        %{
          type: :column,
          props: %{gap: 10},
          children:
            [
              %{type: :text, props: %{text: "Simulated stocks", text_size: :sm, font_weight: "semibold", text_color: :on_surface}}
            ] ++ rows
        }
      ]
    }
  end

  defp stock_row(stock) do
    color = if stock.delta >= 0, do: "#16a34a", else: "#dc2626"
    sign = if stock.delta >= 0, do: "+", else: ""

    %{
      type: :row,
      props: %{gap: 10, align: :center},
      children: [
        %{type: :text, props: %{text: stock.symbol, text_size: :sm, font_weight: "semibold", text_color: :on_surface}},
        %{type: :text, props: %{text: "$#{format_price(stock.price)}", text_size: :sm, text_color: :on_surface}},
        %{type: :text, props: %{text: "#{sign}#{format_price(stock.delta)}", text_size: :sm, text_color: color}}
      ]
    }
  end

  defp control_button(text, event) do
    %{
      type: :button,
      props: %{
        text: text,
        on_tap: event,
        background: :surface,
        text_color: :on_surface,
        border_color: :border,
        border_width: 1,
        padding: 10,
        corner_radius: 10
      }
    }
  end

  # --- Events ---

  def handle_event(:inc_count, _, socket), do: {:noreply, update_count(socket, socket.assigns.stock_count + 1)}
  def handle_event(:dec_count, _, socket), do: {:noreply, update_count(socket, socket.assigns.stock_count - 1)}

  def handle_event(:reset_count, _, socket) do
    {:noreply, update_count(socket, socket.assigns.default_stock_count)}
  end

  def handle_event(:inc_interval, _, socket), do: {:noreply, update_interval(socket, socket.assigns.update_interval_ms + @interval_step)}
  def handle_event(:dec_interval, _, socket), do: {:noreply, update_interval(socket, socket.assigns.update_interval_ms - @interval_step)}

  def handle_event(:reset_interval, _, socket) do
    {:noreply, update_interval(socket, socket.assigns.default_update_interval_ms)}
  end

  def handle_event(:toggle_running, _, socket) do
    running = !socket.assigns.running
    socket = Dala.Socket.assign(socket, :running, running)

    if running do
      tick_ref = socket.assigns.tick_ref + 1
      schedule_tick(socket.assigns.update_interval_ms, tick_ref)

      {:noreply,
       socket
       |> Dala.Socket.assign(:tick_ref, tick_ref)
       |> Dala.Socket.assign(:status, "Updates resumed.")}
    else
      {:noreply, Dala.Socket.assign(socket, :status, "Updates paused.")}
    end
  end

  def handle_event(:save_config, _, socket) do
    config = %{
      stock_count: socket.assigns.stock_count,
      update_interval_ms: socket.assigns.update_interval_ms
    }

    Dala.Platform.State.put(@config_key, config)

    {:noreply, Dala.Socket.assign(socket, :status, "Saved runtime config to Dala.Platform.State.")}
  end

  # --- Ticks ---

  def handle_info(:__init__, socket) do
    defaults = config_defaults()
    persisted = Dala.Platform.State.get(@config_key, %{})

    stock_count =
      persisted
      |> value_for(:stock_count)
      |> normalize_count(defaults.stock_count)

    interval_ms =
      persisted
      |> value_for(:update_interval_ms)
      |> normalize_interval(defaults.update_interval_ms)

    socket =
      socket
      |> Dala.Socket.assign(:default_stock_count, defaults.stock_count)
      |> Dala.Socket.assign(:default_update_interval_ms, defaults.update_interval_ms)
      |> Dala.Socket.assign(:stock_count, stock_count)
      |> Dala.Socket.assign(:update_interval_ms, interval_ms)
      |> Dala.Socket.assign(:stocks, generate_stocks(stock_count))
      |> Dala.Socket.assign(:running, true)
      |> Dala.Socket.assign(:tick_ref, 0)
      |> Dala.Socket.assign(:last_tick_at, nil)
      |> Dala.Socket.assign(:status, "Loaded config (defaults + persisted runtime overrides).")

    schedule_tick(socket.assigns.update_interval_ms, socket.assigns.tick_ref)
    {:noreply, socket}
  end

  def handle_info({:tick, ref}, socket) do
    cond do
      ref != socket.assigns.tick_ref ->
        {:noreply, socket}

      not socket.assigns.running ->
        {:noreply, socket}

      true ->
        stocks = Enum.map(socket.assigns.stocks, &random_walk/1)
        now = Time.utc_now() |> Time.truncate(:second) |> Time.to_iso8601()
        schedule_tick(socket.assigns.update_interval_ms, ref)

        {:noreply,
         socket
         |> Dala.Socket.assign(:stocks, stocks)
         |> Dala.Socket.assign(:last_tick_at, now)}
    end
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  # --- Helpers ---

  defp update_count(socket, count) do
    count = normalize_count(count, socket.assigns.stock_count)
    stocks = resize_stocks(socket.assigns.stocks, count)

    socket
    |> Dala.Socket.assign(:stock_count, count)
    |> Dala.Socket.assign(:stocks, stocks)
    |> Dala.Socket.assign(:status, "Stock count set to #{count} (runtime).")
    |> persist_config()
  end

  defp update_interval(socket, interval_ms) do
    interval_ms = normalize_interval(interval_ms, socket.assigns.update_interval_ms)
    tick_ref = socket.assigns.tick_ref + 1
    schedule_tick(interval_ms, tick_ref)

    socket
    |> Dala.Socket.assign(:update_interval_ms, interval_ms)
    |> Dala.Socket.assign(:tick_ref, tick_ref)
    |> Dala.Socket.assign(:status, "Update interval set to #{interval_ms} ms (runtime).")
    |> persist_config()
  end

  defp persist_config(socket) do
    Dala.Platform.State.put(@config_key, %{
      stock_count: socket.assigns.stock_count,
      update_interval_ms: socket.assigns.update_interval_ms
    })

    socket
  end

  defp config_defaults do
    %{
      stock_count:
        Application.get_env(:stocks_dashboard_app, :default_stock_count, 5)
        |> normalize_count(5),
      update_interval_ms:
        Application.get_env(:stocks_dashboard_app, :default_update_interval_ms, 1000)
        |> normalize_interval(1000)
    }
  end

  defp value_for(map, key) when is_map(map) do
    Map.get(map, key) || Map.get(map, Atom.to_string(key))
  end

  defp value_for(_other, _key), do: nil

  defp normalize_count(value, _default) when is_integer(value), do: min(@max_stocks, max(@min_stocks, value))
  defp normalize_count(value, default) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, _} -> normalize_count(parsed, default)
      :error -> default
    end
  end
  defp normalize_count(_value, default), do: default

  defp normalize_interval(value, _default) when is_integer(value), do: min(@max_interval, max(@min_interval, value))
  defp normalize_interval(value, default) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, _} -> normalize_interval(parsed, default)
      :error -> default
    end
  end
  defp normalize_interval(_value, default), do: default

  defp generate_stocks(count) do
    symbols =
      ~w(AAPL GOOG MSFT AMZN TSLA NVDA META NFLX AMD ORCL INTC IBM SAP SHOP SQ PYPL ADBE CRM UBER ABNB)

    symbols
    |> Enum.take(count)
    |> Enum.with_index(1)
    |> Enum.map(fn {symbol, i} ->
      price = 50.0 + i * 7.5
      %{symbol: symbol, price: price, delta: 0.0}
    end)
  end

  defp resize_stocks(stocks, count) when count <= length(stocks), do: Enum.take(stocks, count)

  defp resize_stocks(stocks, count) do
    existing = MapSet.new(stocks, & &1.symbol)

    symbols =
      ~w(AAPL GOOG MSFT AMZN TSLA NVDA META NFLX AMD ORCL INTC IBM SAP SHOP SQ PYPL ADBE CRM UBER ABNB)

    new_symbols =
      symbols
      |> Enum.reject(&MapSet.member?(existing, &1))
      |> Enum.take(count - length(stocks))

    stocks ++
      Enum.map(new_symbols, fn symbol ->
        %{symbol: symbol, price: 80.0 + :rand.uniform() * 40.0, delta: 0.0}
      end)
  end

  defp random_walk(stock) do
    delta = (:rand.uniform() - 0.5) * 2.0
    new_price = max(1.0, stock.price + delta)
    %{stock | price: new_price, delta: new_price - stock.price}
  end

  defp schedule_tick(interval_ms, ref) do
    Process.send_after(self(), {:tick, ref}, interval_ms)
  end

  defp format_price(value) when is_float(value), do: :erlang.float_to_binary(value, decimals: 2)
  defp format_price(value), do: to_string(value)
end

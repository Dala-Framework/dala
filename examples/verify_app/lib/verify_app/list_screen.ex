defmodule VerifyApp.ListScreen do
  @moduledoc "Rock Paper Scissors — each round is persisted with CubDB."
  use Dala.Screen, event_delivery: :legacy

  @choices ~w(rock paper scissors)
  @emoji %{"rock" => "🪨", "paper" => "📄", "scissors" => "✂️"}

  def mount(_params, _session, socket) do
    socket =
      socket
      |> Dala.Socket.assign(:rounds, load_rounds())
      |> Dala.Socket.assign(:pending, nil)
      |> Dala.Ui.List.put_renderer(:history, &history_row/1)

    {:ok, socket}
  end

  def render(assigns) do
    Dala.Ui.Widgets.scroll([background: :background], [
      Dala.Ui.Widgets.column(
        [background: :background, padding: :space_lg, gap: :space_md, fill_width: true],
        [
          Dala.Ui.Widgets.row([justify_content: :space_between, align_items: :center], [
            Dala.Ui.Widgets.column([gap: 2], [
              Dala.Ui.Widgets.text(
                text: "Rock Paper Scissors",
                text_size: :xl,
                font_weight: "bold",
                text_color: :on_surface
              ),
              Dala.Ui.Widgets.text(
                text: "Play rounds and keep a local history.",
                text_size: :sm,
                text_color: :muted
              )
            ]),
            Dala.Ui.Widgets.button(
              text: "Back",
              on_tap: :back,
              background: :surface,
              text_color: :on_surface,
              border_color: :border,
              border_width: 1,
              padding: :space_sm,
              corner_radius: 10,
              accessibility_id: "rps-back"
            )
          ]),
          score_bar(assigns),
          Dala.Ui.Widgets.box(
            [
              background: :surface,
              padding: :space_lg,
              corner_radius: 20,
              border_color: :border,
              border_width: 1
            ],
            [
              Dala.Ui.Widgets.row([fill_width: true, align_items: :center], [
                arena_cell(user_emoji(assigns), "You", 1, false),
                Dala.Ui.Widgets.text(
                  text: "VS",
                  text_size: :sm,
                  text_color: :muted,
                  padding: :space_sm,
                  font_weight: "semibold"
                ),
                arena_cell(cpu_widget(assigns), "CPU", 1, true)
              ])
            ]
          ),
          Dala.Ui.Widgets.column([gap: :space_sm], [
            Dala.Ui.Widgets.text(
              text: "Choose your move",
              text_size: :sm,
              font_weight: "semibold",
              text_color: :on_surface
            ),
            Dala.Ui.Widgets.row([fill_width: true, gap: 8], [
              choice_button("🪨 Rock", :pick_rock, busy?(assigns)),
              choice_button("📄 Paper", :pick_paper, busy?(assigns)),
              choice_button("✂️  Scissors", :pick_scissors, busy?(assigns))
            ])
          ]),
          Dala.Ui.Widgets.column([gap: :space_sm], [
            Dala.Ui.Widgets.text(
              text: "Recent rounds",
              text_size: :sm,
              font_weight: "semibold",
              text_color: :on_surface
            ),
            Dala.Ui.Widgets.box(
              [
                background: :surface,
                padding: :space_xs,
                corner_radius: 16,
                border_color: :border,
                border_width: 1
              ],
              [
                Dala.Ui.Widgets.list(id: :history, items: assigns.rounds)
              ]
            )
          ])
        ]
      )
    ])
  end

  def handle_event(:pick_rock, _params, socket), do: pick(socket, "rock")
  def handle_event(:pick_paper, _params, socket), do: pick(socket, "paper")
  def handle_event(:pick_scissors, _params, socket), do: pick(socket, "scissors")

  # Reveal fires after the 800 ms suspense delay.
  def handle_info(:reveal, %{assigns: %{pending: nil}} = socket) do
    {:noreply, socket}
  end

  def handle_info(:reveal, socket) do
    %{user: user, computer: computer} = socket.assigns.pending
    result = outcome(user, computer)

    {:ok, _id} = VerifyApp.Rounds.add(user, computer, result)

    socket =
      socket
      |> Dala.Socket.assign(:rounds, load_rounds())
      |> Dala.Socket.assign(:pending, nil)

    {:noreply, socket}
  end

  def handle_event(:back, _params, socket) do
    {:noreply, Dala.Socket.pop_screen(socket)}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  # ── Private: game logic ───────────────────────────────────────────────

  defp pick(%{assigns: %{pending: p}} = socket, _) when not is_nil(p), do: {:noreply, socket}

  defp pick(socket, user) do
    computer = Enum.random(@choices)
    Process.send_after(self(), :reveal, 800)
    {:noreply, Dala.Socket.assign(socket, :pending, %{user: user, computer: computer})}
  end

  defp outcome("rock", "scissors"), do: "win"
  defp outcome("paper", "rock"), do: "win"
  defp outcome("scissors", "paper"), do: "win"
  defp outcome(same, same), do: "draw"
  defp outcome(_, _), do: "loss"

  defp tally(rounds) do
    Enum.reduce(rounds, %{win: 0, loss: 0, draw: 0}, fn r, acc ->
      Map.update!(acc, String.to_atom(r.result), &(&1 + 1))
    end)
  end

  defp load_rounds do
    VerifyApp.Rounds.list()
  end

  defp score_bar(assigns) do
    score = tally(assigns.rounds)

    Dala.Ui.Widgets.box(
      [
        background: :surface,
        padding: :space_sm,
        corner_radius: 16,
        border_color: :border,
        border_width: 1
      ],
      [
        Dala.Ui.Widgets.row([fill_width: true], [
          score_cell("#{score.win}", "You", :green_400),
          score_cell("#{score.draw}", "Draw", :muted),
          score_cell("#{score.loss}", "CPU", :red_400)
        ])
      ]
    )
  end

  defp score_cell(value, label, color) do
    Dala.Ui.Widgets.column([fill_width: true, padding: :space_xs], [
      Dala.Ui.Widgets.text(
        text: value,
        text_size: :"2xl",
        text_color: color,
        text_align: "center",
        font_weight: "bold"
      ),
      Dala.Ui.Widgets.text(text: label, text_size: :xs, text_color: :muted, text_align: "center")
    ])
  end

  defp user_emoji(assigns) do
    pending = assigns.pending
    last = List.first(assigns.rounds)

    cond do
      pending -> @emoji[pending.user]
      last -> @emoji[last.user_choice]
      true -> "🤔"
    end
  end

  defp cpu_widget(assigns) do
    pending = assigns.pending
    last = List.first(assigns.rounds)

    cond do
      pending -> :spinner
      last -> @emoji[last.computer_choice]
      true -> "🤔"
    end
  end

  defp busy?(assigns), do: not is_nil(assigns.pending)

  defp arena_cell(:spinner, label, _weight, _right) do
    Dala.Ui.Widgets.column([fill_width: true, padding: :space_sm], [
      Dala.Ui.Widgets.progress_bar(color: :primary),
      Dala.Ui.Widgets.spacer(size: 6),
      Dala.Ui.Widgets.text(text: label, text_size: :sm, text_color: :muted, text_align: "center")
    ])
  end

  defp arena_cell(emoji, label, _weight, _right) do
    Dala.Ui.Widgets.column([fill_width: true, padding: :space_sm], [
      Dala.Ui.Widgets.text(text: emoji, text_size: :"4xl", text_align: "center"),
      Dala.Ui.Widgets.spacer(size: 6),
      Dala.Ui.Widgets.text(text: label, text_size: :sm, text_color: :muted, text_align: "center")
    ])
  end

  defp choice_button(label, event, disabled) do
    bg = if(disabled, do: :surface, else: :primary)
    fg = if(disabled, do: :muted, else: :on_primary)

    Dala.Ui.Widgets.button(
      text: label,
      fill_width: true,
      background: bg,
      text_color: fg,
      text_size: :base,
      padding: :space_md,
      disabled: disabled,
      on_tap: event
    )
  end

  # ── Private: history row renderer ────────────────────────────────────────────

  defp history_row(%VerifyApp.Round{} = round) do
    {badge, color} =
      case round.result do
        "win" -> {"W", :green_400}
        "loss" -> {"L", :red_400}
        _ -> {"D", :muted}
      end

    Dala.Ui.Widgets.row(
      [
        fill_width: true,
        background: :surface,
        padding_top: 12,
        padding_bottom: 12,
        padding_left: :space_md,
        padding_right: :space_md
      ],
      [
        # User side
        Dala.Ui.Widgets.column([fill_width: true], [
          Dala.Ui.Widgets.text(
            text: @emoji[round.user_choice],
            text_size: :"2xl",
            text_align: "center"
          ),
          Dala.Ui.Widgets.text(
            text: "You",
            text_size: :xs,
            text_color: :muted,
            text_align: "center"
          )
        ]),
        # Result badge
        Dala.Ui.Widgets.column([padding: :space_sm], [
          Dala.Ui.Widgets.text(
            text: badge,
            text_size: :lg,
            text_color: color,
            font_weight: "bold",
            text_align: "center"
          ),
          Dala.Ui.Widgets.text(
            text: format_time(round.inserted_at),
            text_size: :xs,
            text_color: :muted,
            text_align: "center"
          )
        ]),
        # CPU side
        Dala.Ui.Widgets.column([fill_width: true], [
          Dala.Ui.Widgets.text(
            text: @emoji[round.computer_choice],
            text_size: :"2xl",
            text_align: "center"
          ),
          Dala.Ui.Widgets.text(
            text: "CPU",
            text_size: :xs,
            text_color: :muted,
            text_align: "center"
          )
        ])
      ]
    )
  end

  defp format_time(%NaiveDateTime{} = dt) do
    diff = NaiveDateTime.diff(NaiveDateTime.utc_now(), dt)

    cond do
      diff < 10 -> "just now"
      diff < 60 -> "#{diff}s ago"
      diff < 3600 -> "#{div(diff, 60)}m ago"
      true -> "#{div(diff, 3600)}h ago"
    end
  end

  defp header do
    Dala.Ui.Widgets.text(
      text: "🪨📄✂️  Rock Paper Scissors",
      text_size: :xl,
      text_color: :on_primary,
      background: :primary,
      padding: :space_md,
      fill_width: true
    )
  end

  defp back_button do
    Dala.Ui.Widgets.button(
      text: "← Back",
      fill_width: true,
      background: :surface_raised,
      text_color: :on_surface,
      text_size: :lg,
      padding: :space_sm,
      on_tap: :back
    )
  end
end

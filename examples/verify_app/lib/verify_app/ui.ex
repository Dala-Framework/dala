defmodule VerifyApp.UI do
  @moduledoc false
  alias Dala.Ui.Widgets, as: W

  def screen(title, subtitle, children, opts \\ []) do
    back? = Keyword.get(opts, :back, true)
    id = Keyword.get(opts, :id)

    header_children =
      [
        W.column([gap: 2, fill_width: true], [
          W.text(
            text: title,
            text_size: :xl,
            font_weight: "bold",
            text_color: :on_surface,
            accessibility_id: id
          ),
          W.text(text: subtitle, text_size: :sm, text_color: :muted, line_height: 1.4)
        ])
      ] ++
        if(back?, do: [back_button()], else: [])

    W.scroll([background: :background], [
      W.column([background: :background, padding: :space_lg, gap: :space_md], [
        W.row(
          [justify_content: :space_between, align_items: :start, gap: :space_sm],
          header_children
        )
        | List.wrap(children)
      ])
    ])
  end

  def card(children, opts \\ []) do
    props =
      [
        background: :surface,
        padding: Keyword.get(opts, :padding, :space_md),
        corner_radius: 18,
        border_color: :border,
        border_width: 1,
        gap: Keyword.get(opts, :gap, :space_sm)
      ]

    W.box(props, [W.column([gap: Keyword.get(opts, :gap, :space_sm)], List.wrap(children))])
  end

  def section(title, subtitle \\ nil) do
    children =
      [W.text(text: title, text_size: :sm, font_weight: "semibold", text_color: :on_surface)] ++
        if(subtitle, do: [W.text(text: subtitle, text_size: :xs, text_color: :muted)], else: [])

    W.column([gap: 2, padding_left: :space_xs], children)
  end

  def action(label, tag, opts \\ []) do
    W.button(
      text: label,
      on_tap: tag,
      background: Keyword.get(opts, :background, :surface),
      text_color: Keyword.get(opts, :text_color, :on_surface),
      border_color: :border,
      border_width: 1,
      padding: :space_md,
      corner_radius: 12,
      fill_width: true,
      accessibility_id: Keyword.get(opts, :id)
    )
  end

  def primary_action(label, tag, opts \\ []) do
    action(label, tag, Keyword.merge([background: :primary, text_color: :on_primary], opts))
  end

  def back_button(opts \\ []) do
    W.button(
      text: Keyword.get(opts, :label, "Back"),
      on_tap: Keyword.get(opts, :tag, :back),
      background: :surface,
      text_color: :on_surface,
      border_color: :border,
      border_width: 1,
      padding: :space_sm,
      corner_radius: 10,
      accessibility_id: Keyword.get(opts, :id, "back")
    )
  end

  def info(label, value, opts \\ []) do
    W.box(
      [
        background: :background,
        padding: :space_sm,
        corner_radius: 12,
        border_color: :border,
        border_width: 1,
        fill_width: true
      ],
      [
        W.column([gap: 2], [
          W.text(text: label, text_size: :xs, text_color: :muted),
          W.text(
            text: to_string(value),
            text_size: :sm,
            font_weight: "medium",
            text_color: :on_surface,
            accessibility_id: Keyword.get(opts, :id)
          )
        ])
      ]
    )
  end

  def note(text, opts \\ []) do
    W.text(
      text: text,
      text_size: Keyword.get(opts, :size, :sm),
      text_color: Keyword.get(opts, :color, :muted),
      accessibility_id: Keyword.get(opts, :id)
    )
  end
end

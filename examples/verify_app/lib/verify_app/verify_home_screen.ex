defmodule VerifyApp.VerifyHomeScreen do
  @moduledoc "Home screen linking to each verification tier."
  use Dala.Screen, event_delivery: :legacy

  alias Dala.Ui.Widgets, as: W

  @sections [
    %{
      title: "Core checks",
      subtitle: "Runtime, state, and event flow",
      items: [
        %{label: "P0 Core", detail: "Counter, events, logs", tag: :open_core}
      ]
    },
    %{
      title: "UI showcase",
      subtitle: "Components and interaction patterns",
      items: [
        %{label: "UI Gallery", detail: "58 component catalog", tag: :open_gallery},
        %{label: "UI Features", detail: "Layouts, forms, feedback", tag: :open_ui},
        %{label: "Template Home", detail: "Default app starter", tag: :open_template_home}
      ]
    },
    %{
      title: "Platform",
      subtitle: "Data, device, and media surfaces",
      items: [
        %{label: "Data & Platform", detail: "Storage, network, system APIs", tag: :open_data},
        %{label: "Device / Media / ML", detail: "Camera, audio, sensors, ML", tag: :open_device}
      ]
    },
    %{
      title: "Templates",
      subtitle: "Focused sample screens",
      items: [
        %{label: "Text Input", detail: "Keyboard and editing", tag: :open_text},
        %{label: "Storage", detail: "Files and persistence", tag: :open_storage},
        %{label: "Camera", detail: "Capture flow", tag: :open_camera},
        %{label: "Audio", detail: "Playback and recording", tag: :open_audio},
        %{label: "Dice (DSL)", detail: "Declarative screen sample", tag: :open_dice}
      ]
    }
  ]

  def mount(_params, _session, socket), do: {:ok, Dala.Socket.assign(socket, opened: "none")}

  def render(assigns) do
    W.scroll([background: :background], [
      W.column(
        [background: :background, padding: :space_lg, gap: :space_md],
        [
          hero(assigns.opened),
          for(section <- @sections, do: section_card(section))
        ]
        |> List.flatten()
      )
    ])
  end

  def handle_event(:open_core, _p, s), do: push(s, :open_core, VerifyApp.CoreScreen)
  def handle_event(:open_gallery, _p, s), do: push(s, :open_gallery, VerifyApp.GalleryScreen)
  def handle_event(:open_ui, _p, s), do: push(s, :open_ui, VerifyApp.UiFeaturesScreen)
  def handle_event(:open_data, _p, s), do: push(s, :open_data, VerifyApp.DataPlatformScreen)
  def handle_event(:open_device, _p, s), do: push(s, :open_device, VerifyApp.DeviceMediaMlScreen)

  def handle_event(:open_template_home, _p, s),
    do: push(s, :open_template_home, VerifyApp.HomeScreen)

  def handle_event(:open_text, _p, s), do: push(s, :open_text, VerifyApp.TextScreen)
  def handle_event(:open_storage, _p, s), do: push(s, :open_storage, VerifyApp.StorageScreen)
  def handle_event(:open_camera, _p, s), do: push(s, :open_camera, VerifyApp.CameraScreen)
  def handle_event(:open_audio, _p, s), do: push(s, :open_audio, VerifyApp.AudioScreen)
  def handle_event(:open_dice, _p, s), do: push(s, :open_dice, VerifyApp.DiceScreen)

  defp push(socket, tag, module) do
    {:noreply,
     socket
     |> Dala.Socket.assign(:opened, to_string(tag))
     |> Dala.Socket.push_screen(module)}
  end

  defp hero(opened) do
    W.box(
      [
        background: :surface,
        padding: :space_lg,
        corner_radius: 20,
        border_color: :border,
        border_width: 1
      ],
      [
        W.column([gap: :space_xs], [
          W.text(
            text: "Dala Verify",
            text_size: :xl,
            font_weight: "bold",
            text_color: :on_surface,
            accessibility_id: "verify-title"
          ),
          W.text(
            text: "A modern workspace for checking runtime, UI, and platform features.",
            text_size: :sm,
            text_color: :muted,
            line_height: 1.4
          ),
          W.spacer(size: 8),
          W.row([gap: :space_sm, align_items: :center], [
            W.box([background: :primary, padding_left: :space_sm, padding_right: :space_sm, padding_top: 4, padding_bottom: 4, corner_radius: 999], [
              W.text(text: "v5 bridge", text_size: :xs, text_color: :on_primary, font_weight: "medium")
            ]),
            W.text(
              text: "Last opened: #{opened}",
              text_size: :xs,
              text_color: :muted,
              accessibility_id: "verify-opened"
            )
          ])
        ])
      ]
    )
  end

  defp section_card(%{title: title, subtitle: subtitle, items: items}) do
    W.column([gap: :space_sm], [
      W.column([gap: 2, padding_left: :space_xs], [
        W.text(text: title, text_size: :base, font_weight: "semibold", text_color: :on_surface),
        W.text(text: subtitle, text_size: :xs, text_color: :muted)
      ]),
      W.box(
        [
          background: :surface,
          padding: :space_sm,
          corner_radius: 16,
          border_color: :border,
          border_width: 1
        ],
        [
          W.column(
            [gap: :space_xs],
            Enum.map(items, &nav_item/1)
          )
        ]
      )
    ])
  end

  defp nav_item(%{label: label, detail: detail, tag: tag}) do
    W.pressable(
      [
        on_press: tag,
        background: :background,
        padding: :space_md,
        corner_radius: 12,
        border_color: :border,
        border_width: 1,
        accessibility_id: "nav-#{tag}"
      ],
      [
        W.row([justify_content: :space_between, align_items: :center, fill_width: true], [
          W.column([gap: 2], [
            W.text(text: label, text_size: :base, font_weight: "medium", text_color: :on_surface),
            W.text(text: detail, text_size: :xs, text_color: :muted)
          ]),
          W.text(text: "›", text_size: :lg, text_color: :primary)
        ])
      ]
    )
  end
end

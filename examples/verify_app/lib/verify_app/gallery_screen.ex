defmodule VerifyApp.GalleryScreen do
  @moduledoc "Full UI component gallery covering all 58 protocol component kinds."
  use Dala.Screen, event_delivery: :legacy

  alias Dala.Ui.Widgets, as: W

  def mount(_params, _session, socket) do
    {:ok, Dala.Socket.assign(socket, last_event: "none", dropdown_value: "one", page: 0)}
  end

  def render(assigns) do
    W.scroll([background: :background], [
      W.column([background: :background, padding: :space_lg, gap: :space_md], [
        W.row([justify_content: :space_between, align_items: :start], [
          W.column([gap: 2], [
            W.text(
              text: "Component gallery",
              text_size: :xl,
              font_weight: "bold",
              text_color: :on_surface
            ),
            W.text(
              text: "All supported UI primitives in one place.",
              text_size: :sm,
              text_color: :muted
            )
          ]),
          W.button(
            text: "Back",
            on_tap: :back,
            background: :surface,
            text_color: :on_surface,
            border_color: :border,
            border_width: 1,
            padding: :space_sm,
            corner_radius: 10,
            accessibility_id: "gallery-back"
          )
        ]),
        W.box(
          [
            background: :surface,
            padding: :space_md,
            corner_radius: 16,
            border_color: :border,
            border_width: 1
          ],
          [
            W.row([gap: :space_sm], [
              info("Status", assigns.last_event, "gallery-status"),
              info("Dropdown", assigns.dropdown_value, "gallery-dropdown"),
              info("Pager", "#{assigns.page}", "gallery-page")
            ])
          ]
        )
        | Enum.map(entries(), fn {name, node} ->
            W.box(
              [
                background: :surface,
                padding: :space_md,
                corner_radius: 14,
                border_color: :border,
                border_width: 1
              ],
              [
                W.column([gap: :space_sm], [
                  W.text(
                    text: name,
                    text_size: :xs,
                    text_color: :muted,
                    accessibility_id: "gallery-label-#{name}"
                  ),
                  node
                ])
              ]
            )
          end)
      ])
    ])
  end

  def handle_event(:back, _params, socket), do: {:noreply, Dala.Socket.pop_screen(socket)}

  def handle_event({:change, :dropdown_changed, value}, _params, socket) do
    {:noreply,
     Dala.Socket.assign(socket, last_event: "dropdown_changed", dropdown_value: to_string(value))}
  end

  def handle_event({:change, :page_changed, page}, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, last_event: "page_changed", page: page)}
  end

  def handle_event(event, _params, socket) do
    event_name = format_event(event)
    {:noreply, Dala.Socket.assign(socket, last_event: event_name)}
  end

  defp info(label, value, id) do
    W.box(
      [
        background: :background,
        padding: :space_sm,
        corner_radius: 10,
        border_color: :border,
        border_width: 1,
        fill_width: true
      ],
      [
        W.column([gap: 2], [
          W.text(text: label, text_size: :xs, text_color: :muted),
          W.text(
            text: value,
            text_size: :sm,
            font_weight: "medium",
            text_color: :on_surface,
            accessibility_id: id
          )
        ])
      ]
    )
  end

  defp format_event({:change, tag, value}), do: "#{tag}=#{inspect(value)}"
  defp format_event(tag), do: to_string(tag)

  defp entries do
    [
      {"activity_indicator", W.activity_indicator([])},
      {"app_bar", W.app_bar(title: "Gallery")},
      {"avatar", W.avatar(fallback: "VG")},
      {"badge", W.badge([count: 3], [W.text(text: "badge")])},
      {"bottom_sheet", W.bottom_sheet([visible: false], [W.text(text: "sheet")])},
      {"box", W.box([], [W.text(text: "box")])},
      {"button",
       W.button(
         background: :primary,
         text_color: :on_primary,
         text: "Gallery Button",
         on_tap: :gallery_button
       )},
      {"camera_preview", W.camera_preview([])},
      {"card", W.card([], [W.text(text: "card")])},
      {"carousel",
       W.carousel(id: :gallery_carousel, items: [%{text: "Slide 1"}, %{text: "Slide 2"}])},
      {"checkbox", W.checkbox(value: true, label: "Checkbox", on_change: :gallery_checkbox)},
      {"chip", W.chip(label: "Chip", on_tap: :gallery_chip)},
      {"column", W.column([], [W.text(text: "column")])},
      {"date_picker", W.date_picker(visible: false, title: "Pick date")},
      {"divider", W.divider([])},
      {"dropdown_select",
       W.dropdown_select(
         label: "Pick",
         options: [%{label: "One", value: "one"}, %{label: "Two", value: "two"}],
         value: "one",
         on_change: :dropdown_changed
       )},
      {"empty_state", W.empty_state(title: "Empty", message: "Nothing here")},
      {"fab", W.fab(icon: "plus", on_tap: :gallery_fab)},
      {"grid", W.grid([columns: 2], [W.text(text: "grid a"), W.text(text: "grid b")])},
      {"icon", W.icon(name: "house")},
      {"icon_button", W.icon_button(icon: "gear", on_tap: :gallery_icon_button)},
      {"image", W.image(src: "")},
      {"list", W.list(id: :gallery_list, items: [%{id: "one", text: "List row"}])},
      {"list_item",
       %{
         type: :list_item,
         props: %{on_tap: :gallery_list_item},
         children: [W.text(text: "list_item")]
       }},
      {"link", W.link(text: "Open example", url: "https://example.com", on_tap: :link_tapped)},
      {"menu", W.menu(items: [%{id: "menu_one", label: "Menu one"}], visible: false)},
      {"modal", W.modal(%{visible: false}, [W.text(text: "modal")])},
      {"native_view",
       W.native_view(VerifyApp.NativeProbe, id: :gallery_native, label: "native probe")},
      {"nav_bar",
       W.nav_bar(items: [%{id: "home", label: "Home", icon: "house"}], active: "home")},
      {"nav_drawer",
       W.nav_drawer(items: [%{id: "home", label: "Home"}], active: "home", visible: false)},
      {"nav_rail",
       W.nav_rail(items: [%{id: "home", label: "Home", icon: "house"}], active: "home")},
      {"pager",
       W.pager([index: 0, show_indicator: true, on_change: :page_changed], [
         W.text(text: "Page 1"),
         W.text(text: "Page 2")
       ])},
      {"pressable", W.pressable([on_press: :gallery_pressable], [W.text(text: "pressable")])},
      {"progress_bar", W.progress_bar(progress: 0.5)},
      {"radio", W.radio(selected: true, label: "Radio", on_select: :gallery_radio)},
      {"refresh_control", W.refresh_control(on_refresh: :gallery_refresh)},
      {"rich_text",
       W.rich_text(text: "Hello bold", spans: [%{text: "Hello "}, %{text: "bold", bold: true}])},
      {"row", W.row([], [W.text(text: "row")])},
      {"safe_area", W.safe_area([], [W.text(text: "safe_area")])},
      {"scroll", W.scroll([], [W.text(text: "scroll")])},
      {"search_bar", W.search_bar(placeholder: "Search", on_change: :gallery_search)},
      {"segmented_button",
       W.segmented_button(segments: ["One", "Two"], selected: 0, on_select: :gallery_segment)},
      {"skeleton", W.skeleton([])},
      {"slider",
       W.slider(value: 0.5, min_value: 0.0, max_value: 1.0, on_change: :gallery_slider)},
      {"snackbar", W.snackbar(message: "Snack", visible: false)},
      {"spacer", W.spacer(size: 8)},
      {"status_bar", W.status_bar([])},
      {"stepper", W.stepper(steps: ["One", "Two"], current: 0)},
      {"switch", W.switch(value: true, text: "Switch", on_toggle: :gallery_switch)},
      {"swipe_actions",
       W.swipe_actions(
         [trailing_actions: [%{id: "delete", label: "Delete"}], on_action: :swipe_action],
         [W.text(text: "Swipe me")]
       )},
      {"tab_bar",
       W.tab_bar(tabs: [%{id: "one", label: "One", icon: "house"}], active_tab: "one")},
      {"text", W.text(text: "text")},
      {"text_field", W.text_field(placeholder: "Text field", on_change: :gallery_text_field)},
      {"time_picker", W.time_picker(visible: false, title: "Pick time")},
      {"toggle", W.toggle(value: true, text: "Toggle", on_change: :gallery_toggle)},
      {"tooltip", W.tooltip([text: "Tooltip"], [W.text(text: "tooltip")])},
      {"video", W.video(src: "")},
      {"webview", W.webview(url: "https://example.com", show_url: true)}
    ]
  end
end

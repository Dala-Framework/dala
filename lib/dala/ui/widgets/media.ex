defmodule Dala.Ui.Widgets.Media do
  @moduledoc false

  @spec image(keyword() | map()) :: map()
  def image(props \\ [])
  def image(props) when is_list(props), do: image(Map.new(props))

  def image(%{} = props) do
    src = props[:src] || props[:source] || ""
    props = Map.put(props, :src, src)

    %{
      type: :image,
      props:
        Map.take(props, [
          :src,
          :source,
          :resize_mode,
          :width,
          :height,
          :corner_radius,
          :background,
          :placeholder_color,
          :accessibility_id,
          :on_error,
          :on_load
        ]),
      children: []
    }
  end

  @spec video(keyword() | map()) :: map()
  def video(props \\ [])
  def video(props) when is_list(props), do: video(Map.new(props))

  def video(%{} = props) do
    src = props[:src] || props[:source] || ""
    props = Map.put(props, :src, src)

    %{
      type: :video,
      props:
        Map.take(props, [
          :src,
          :source,
          :autoplay,
          :loop,
          :muted,
          :controls,
          :width,
          :height,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec camera_preview(keyword() | map()) :: map()
  def camera_preview(props \\ [])
  def camera_preview(props) when is_list(props), do: camera_preview(Map.new(props))

  def camera_preview(%{} = props) do
    %{type: :camera_preview, props: Map.take(props, [:facing, :width, :height]), children: []}
  end

  @spec activity_indicator(keyword() | map()) :: map()
  def activity_indicator(props \\ [])
  def activity_indicator(props) when is_list(props), do: activity_indicator(Map.new(props))

  def activity_indicator(%{} = props) do
    %{
      type: :activity_indicator,
      props: Map.take(props, [:size, :color, :animating, :accessibility_id]),
      children: []
    }
  end

  @spec progress_bar(keyword() | map()) :: map()
  def progress_bar(props \\ [])
  def progress_bar(props) when is_list(props), do: progress_bar(Map.new(props))

  def progress_bar(%{} = props) do
    %{
      type: :progress_bar,
      props:
        Map.take(props, [
          :progress,
          :indeterminate,
          :color,
          :background,
          :height,
          :accessibility_id
        ]),
      children: []
    }
  end

  @spec skeleton(keyword() | map()) :: map()
  def skeleton(props \\ [])
  def skeleton(props) when is_list(props), do: skeleton(Map.new(props))

  def skeleton(%{} = props) do
    %{
      type: :skeleton,
      props:
        Map.take(props, [
          :width,
          :height,
          :corner_radius,
          :color,
          :animate,
          :accessibility_id,
          :accessibility_label,
          :accessibility_hint,
          :accessibility_role,
          :accessibility_value,
          :accessibility_hidden
        ]),
      children: []
    }
  end

  @spec avatar(keyword() | map()) :: map()
  def avatar(props \\ [])
  def avatar(props) when is_list(props), do: avatar(Map.new(props))

  def avatar(%{} = props) do
    %{
      type: :avatar,
      props:
        Map.take(props, [
          :src,
          :fallback,
          :size,
          :shape,
          :background,
          :text_color,
          :on_tap,
          :accessibility_id,
          :accessibility_label,
          :accessibility_hint,
          :accessibility_role,
          :accessibility_value,
          :accessibility_hidden
        ]),
      children: []
    }
  end

  @spec webview(keyword() | map()) :: map()
  def webview(props \\ [])
  def webview(props) when is_list(props), do: webview(Map.new(props))

  def webview(%{} = props) do
    allow_str = (props[:allow] || []) |> Enum.join(",")
    url = props[:url] || props[:source] || ""

    node_props =
      %{url: url, allow: allow_str, show_url: props[:show_url] || false}
      |> then(fn p -> if props[:title], do: Map.put(p, :title, props[:title]), else: p end)
      |> then(fn p -> if props[:width], do: Map.put(p, :width, props[:width]), else: p end)
      |> then(fn p -> if props[:height], do: Map.put(p, :height, props[:height]), else: p end)
      |> then(fn p ->
        if props[:accessibility_id],
          do: Map.put(p, :accessibility_id, props[:accessibility_id]),
          else: p
      end)

    %{type: :web_view, props: node_props, children: []}
  end
end

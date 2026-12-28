defmodule Dala.Ui.Widgets.Media do
  @moduledoc false

  @spec image(keyword() | map()) :: map()
  def image(props \\ [])
  def image(props) when is_list(props), do: image(Map.new(props))
  def image(%{} = props), do: Dala.Ui.Component.build_node(:image, props, [])

  @spec video(keyword() | map()) :: map()
  def video(props \\ [])
  def video(props) when is_list(props), do: video(Map.new(props))
  def video(%{} = props), do: Dala.Ui.Component.build_node(:video, props, [])

  @spec camera_preview(keyword() | map()) :: map()
  def camera_preview(props \\ [])
  def camera_preview(props) when is_list(props), do: camera_preview(Map.new(props))
  def camera_preview(%{} = props), do: Dala.Ui.Component.build_node(:camera_preview, props, [])

  @spec activity_indicator(keyword() | map()) :: map()
  def activity_indicator(props \\ [])
  def activity_indicator(props) when is_list(props), do: activity_indicator(Map.new(props))

  def activity_indicator(%{} = props),
    do: Dala.Ui.Component.build_node(:activity_indicator, props, [])

  @spec progress_bar(keyword() | map()) :: map()
  def progress_bar(props \\ [])
  def progress_bar(props) when is_list(props), do: progress_bar(Map.new(props))
  def progress_bar(%{} = props), do: Dala.Ui.Component.build_node(:progress_bar, props, [])

  @spec skeleton(keyword() | map()) :: map()
  def skeleton(props \\ [])
  def skeleton(props) when is_list(props), do: skeleton(Map.new(props))
  def skeleton(%{} = props), do: Dala.Ui.Component.build_node(:skeleton, props, [])

  @spec avatar(keyword() | map()) :: map()
  def avatar(props \\ [])
  def avatar(props) when is_list(props), do: avatar(Map.new(props))
  def avatar(%{} = props), do: Dala.Ui.Component.build_node(:avatar, props, [])

  @spec webview(keyword() | map()) :: map()
  def webview(props \\ [])
  def webview(props) when is_list(props), do: webview(Map.new(props))
  def webview(%{} = props), do: Dala.Ui.Component.build_node(:webview, props, [])
end

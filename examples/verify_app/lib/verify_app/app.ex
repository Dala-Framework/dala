defmodule VerifyApp.App do
  @moduledoc "Application entry point for VerifyApp."

  use Dala.App, theme: Dala.Theme.Obsidian

  @impl Dala.App
  def navigation(_platform) do
    screens([
      VerifyApp.VerifyHomeScreen,
      VerifyApp.CoreScreen,
      VerifyApp.GalleryScreen,
      VerifyApp.UiFeaturesScreen,
      VerifyApp.UiDetailScreen,
      VerifyApp.DataPlatformScreen,
      VerifyApp.DeviceMediaMlScreen,
      VerifyApp.HomeScreen,
      VerifyApp.TextScreen,
      VerifyApp.ListScreen,
      VerifyApp.DiceScreen,
      VerifyApp.WebViewScreen,
      VerifyApp.AudioScreen,
      VerifyApp.CameraScreen,
      VerifyApp.StorageScreen
    ])

    stack(:main, root: VerifyApp.VerifyHomeScreen)
  end

  @impl Dala.App
  def on_start do
    {:ok, _} = VerifyApp.DB.start_link()
    {:ok, _pid} = Dala.Screen.start_root(VerifyApp.VerifyHomeScreen)
    cookie = Dala.Dist.cookie_from_env("verify_app_DIST_COOKIE", "verify_app")
    Dala.Dist.ensure_started(node: :"verify_app_android@127.0.0.1", cookie: cookie)
  end
end

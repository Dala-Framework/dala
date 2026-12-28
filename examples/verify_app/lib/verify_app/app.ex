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
    {:ok, _} = Application.ensure_all_started(:ecto_sqlite3)
    {:ok, _} = VerifyApp.Repo.start_link()
    Ecto.Migrator.with_repo(VerifyApp.Repo, fn repo ->
      Ecto.Migrator.run(repo, migrations_dir(), :up, all: true)
    end)
    {:ok, _pid} = Dala.Screen.start_root(VerifyApp.VerifyHomeScreen)
    cookie = Dala.Dist.cookie_from_env("verify_app_DIST_COOKIE", "verify_app")
    Dala.Dist.ensure_started(node: :"verify_app_android@127.0.0.1", cookie: cookie)
  end

  defp migrations_dir do
    case System.get_env("DALA_BEAMS_DIR") do
      nil       -> Application.app_dir(:verify_app, "priv/repo/migrations")
      beams_dir -> Path.join([beams_dir, "priv", "repo", "migrations"])
    end
  end
end

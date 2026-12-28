import Config

# Register the Repo so Mix tasks (mix ecto.create, mix ecto.migrate) can
# discover it. The actual database path is configured at runtime in
# VerifyApp.Repo.init/2 via the DALA_DATA_DIR environment variable.
config :verify_app,
  ecto_repos: [VerifyApp.Repo],
  generators: [timestamp_type: :utc_datetime]

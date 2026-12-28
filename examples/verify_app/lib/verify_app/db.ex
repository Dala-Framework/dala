defmodule VerifyApp.DB do
  @moduledoc "CubDB-backed persistence for VerifyApp."

  def start_link(opts \\ []) do
    data_dir = Keyword.get(opts, :data_dir, default_data_dir())
    File.mkdir_p!(data_dir)
    name = Keyword.get(opts, :name, __MODULE__)

    CubDB.start_link(
      data_dir: data_dir,
      name: name,
      auto_file_sync: true,
      auto_compact: true
    )
  end

  def default_data_dir do
    base =
      System.get_env("DALA_DATA_DIR") ||
        Path.join(File.cwd!(), "priv/data")

    Path.join(base, "cubdb")
  end
end

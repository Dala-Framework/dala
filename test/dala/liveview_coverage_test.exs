defmodule Dala.LiveViewCoverageTest do
  use ExUnit.Case, async: false

  test "local_url covers config and default paths" do
    prev = Application.get_env(:dala, :liveview_port)

    on_exit(fn ->
      if prev,
        do: Application.put_env(:dala, :liveview_port, prev),
        else: Application.delete_env(:dala, :liveview_port)

      System.delete_env("dala_LIVEVIEW_PORT")
    end)

    System.delete_env("dala_LIVEVIEW_PORT")
    Application.delete_env(:dala, :liveview_port)
    url = Dala.Platform.LiveView.local_url()
    assert String.starts_with?(url, "http://127.0.0.1:")
    assert String.ends_with?(url, "/")

    Application.put_env(:dala, :liveview_port, 4321)
    assert Dala.Platform.LiveView.local_url("/a") == "http://127.0.0.1:4321/a"

    System.put_env("dala_LIVEVIEW_PORT", "5555")
    assert Dala.Platform.LiveView.local_url("/b") == "http://127.0.0.1:5555/b"
  end
end

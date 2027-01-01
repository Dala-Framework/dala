defmodule Dala.Platform.BackgroundTest do
  use ExUnit.Case, async: true

  alias Dala.Platform.Background

  defmodule RecordingNative do
    def background_acquire(name, title, body, owner_pid) do
      Process.put({__MODULE__, :called}, true)
      Process.put({__MODULE__, :acquire}, {name, title, body, owner_pid})
      Process.get({__MODULE__, :acquire_result}, {:ok, 42, :finite_task})
    end

    def background_release(lease_id) do
      Process.put({__MODULE__, :releases}, [lease_id | Process.get({__MODULE__, :releases}, [])])
      Process.get({__MODULE__, :release_result}, :ok)
    end

    def called?, do: Process.get({__MODULE__, :called}, false)
  end

  defmodule MissingNative do
  end

  defmodule NifNotLoadedNative do
    def background_acquire(_name, _title, _body, _owner_pid),
      do: :erlang.nif_error(:nif_not_loaded)

    def background_release(_lease_id), do: :erlang.nif_error(:nif_not_loaded)
  end

  defmodule ErrorNative do
    def background_acquire(_name, _title, _body, _owner_pid),
      do: Process.get({__MODULE__, :result}, {:error, :permission_denied})

    def background_release(_lease_id), do: :ok
  end

  setup do
    for key <- [:acquire, :acquire_result, :release_result, :releases, :called] do
      Process.delete({RecordingNative, key})
      Process.delete({ErrorNative, :result})
    end

    :ok
  end

  test "acquire/2 forwards defaults and caller pid, returning a lease map" do
    assert {:ok, %{id: 42, mode: :finite_task}} = Background.acquire([], RecordingNative)
    assert Process.get({RecordingNative, :acquire}) == {"Dala background task", "", "", self()}
  end

  test "acquire/2 validates and forwards name and notification options" do
    opts = [name: "upload", notification: %{title: "Uploading", body: "Syncing photos"}]

    assert {:ok, %{id: 42, mode: :finite_task}} = Background.acquire(opts, RecordingNative)

    assert Process.get({RecordingNative, :acquire}) ==
             {"upload", "Uploading", "Syncing photos", self()}
  end

  test "acquire/1 accepts a native module shorthand" do
    assert {:ok, %{id: 42, mode: :finite_task}} = Background.acquire(RecordingNative)
    assert Process.get({RecordingNative, :acquire}) == {"Dala background task", "", "", self()}
  end

  test "acquire normalizes native map lease and foreground mode" do
    Process.put({RecordingNative, :acquire_result}, {:ok, %{id: 8, mode: :foreground_service}})

    assert {:ok, %{id: 8, mode: :foreground_service}} =
             Background.acquire([], RecordingNative)
  end

  test "acquire rejects malformed options without calling native" do
    invalid = [
      "not-a-list",
      [:invalid, "list"],
      [timeout: 100],
      [name: 123],
      [name: ""],
      [notification: "bad"],
      [notification: %{title: "Uploading"}],
      [notification: %{title: "Uploading", body: 1}]
    ]

    for opts <- invalid do
      assert Background.acquire(opts, RecordingNative) == {:error, :invalid_request}
    end

    refute RecordingNative.called?()
  end

  test "acquire returns structured native errors and normalizes unknown errors" do
    for reason <- [:unsupported, :not_configured, :permission_denied, :unavailable] do
      Process.put({ErrorNative, :result}, {:error, reason})
      assert Background.acquire([], ErrorNative) == {:error, reason}
    end

    Process.put({ErrorNative, :result}, {:error, :something_else})
    assert Background.acquire([], ErrorNative) == {:error, :unavailable}
  end

  test "acquire and release normalize missing native code to unsupported" do
    assert Background.acquire([], MissingNative) == {:error, :unsupported}
    assert Background.release(1, MissingNative) == {:error, :unsupported}
    assert Background.acquire([], NifNotLoadedNative) == {:error, :unsupported}
    assert Background.release(1, NifNotLoadedNative) == {:error, :unsupported}
  end

  test "release is idempotent and validates the lease id" do
    assert Background.release(42, RecordingNative) == :ok
    assert Background.release(42, RecordingNative) == :ok
    assert Process.get({RecordingNative, :releases}) == [42, 42]

    assert Background.release(-1, RecordingNative) == {:error, :invalid_request}
    assert Background.release("42", RecordingNative) == {:error, :invalid_request}
    assert Background.release(:lease, RecordingNative) == {:error, :invalid_request}
  end
end

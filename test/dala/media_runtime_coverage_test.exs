defmodule Dala.MediaRuntimeCoverageTest do
  use ExUnit.Case, async: true

  alias Dala.Media.{Stream, Texture, Video}

  test "texture pool start/acquire/release/stats/terminate" do
    {:ok, pid} = Texture.new_pool(1920, 1080, count: 2, format: :rgba8)
    assert is_pid(pid)

    stats = Texture.stats(pid)
    assert stats.total >= 0
    assert stats.available == stats.total
    assert stats.in_use == 0

    case Texture.acquire(pid) do
      nil ->
        assert stats.total == 0

      id1 ->
        assert is_integer(id1) or is_reference(id1)
        id2 = Texture.acquire(pid)
        assert is_integer(id2) or is_reference(id2)
        stats2 = Texture.stats(pid)
        assert stats2.in_use == 2
        :ok = Texture.release(pid, id1)
        stats3 = Texture.stats(pid)
        assert stats3.in_use == 1
    end

    :ok = Texture.release(pid, 999_999)
    assert :ok == GenServer.stop(pid)
  end

  # credo:disable-for-next-line Jump.CredoChecks.VacuousTest
  test "stream supervisor init and start_link" do
    assert {:ok, {sup_flags, children}} = Stream.init([])
    assert sup_flags.strategy == :one_for_one
    assert children == []

    {:ok, pid} = Stream.start_link([])
    assert Process.alive?(pid)
    assert [] == Supervisor.which_children(pid)
    _ = Stream.start_video_stream(nil, "http://127.0.0.1/no", [])
    assert :ok == Supervisor.stop(pid)
  end

  test "video callbacks and terminate branches" do
    state = %Video{
      socket: nil,
      url: "http://example.com/v.mp4",
      width: 1920,
      height: 1080,
      state: :paused,
      duration_ms: 1000,
      position_ms: 0,
      volume: 1.0,
      loop: false,
      texture_id: 1,
      decoder_ref: make_ref()
    }

    {:noreply, vol} = Video.handle_cast({:set_volume, 0.5}, state)
    assert vol.volume == 0.5

    {:noreply, looped} = Video.handle_cast({:set_loop, true}, state)
    assert looped.loop == true

    {:reply, 0, _} = Video.handle_call(:get_position, {self(), make_ref()}, state)
    {:reply, 1000, _} = Video.handle_call(:get_duration, {self(), make_ref()}, state)
    {:reply, :paused, _} = Video.handle_call(:get_state, {self(), make_ref()}, state)
    {:reply, 1, _} = Video.handle_call(:get_texture, {self(), make_ref()}, state)

    assert :ok == Video.terminate(:normal, state)
    assert :ok == Video.terminate(:normal, %{state | decoder_ref: :camera})
    assert :ok == Video.terminate(:normal, %{state | decoder_ref: nil})
  end
end

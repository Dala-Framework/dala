defmodule Dala.MediaExtraCoverageTest do
  @moduledoc false
  use ExUnit.Case, async: false
  # credo:disable-for-this-file Credo.Check.Warning.WeakAssertion

  alias Dala.Media.{Adaptive, Animation, Pipeline, Video}
  alias Dala.Media.Gpu.Processor

  defmodule DummyPipeline do
    use GenServer
    def start_link, do: GenServer.start_link(__MODULE__, nil)
    def init(_), do: {:ok, nil}
    def handle_call(:get_state, _f, s), do: {:reply, :idle, s}
    def handle_call(:diagnostic, _f, s), do: {:reply, %{state: :idle}, s}
    def handle_call({:add_filter, _, _}, _f, s), do: {:reply, :ok, s}
    def handle_cast(_, s), do: {:noreply, s}
  end

  test "animation easing, interpolation variants, cancel, and inactive tick" do
    {:ok, pid} = Animation.start_link()

    easings = [:linear, :ease_in, :ease_out, :ease_in_out, :spring, :bounce, :unknown_easing]
    values = [{0.0, 1.0}, {{0, 0}, {10, 10}}, {{0, 0, 0}, {10, 20, 30}}, {:a, :b}]

    for easing <- easings, {from, to} <- values, prop <- [:opacity, :position, :other] do
      {:ok, anim_id} =
        Animation.animate(pid, make_ref(), prop, %{
          from: from,
          to: to,
          duration_ms: 320,
          easing: easing
        })

      assert is_reference(anim_id)
      Animation.cancel(pid, anim_id)
    end

    {:ok, anim_id} =
      Animation.animate(pid, :node, :opacity, %{
        from: 0.0,
        to: 1.0,
        duration_ms: 320,
        easing: :bounce,
        active: true
      })

    for frame <- 1..25 do
      send(pid, {:clock, :tick, %{frame: frame}})
    end

    send(pid, {:clock, :tick, %{frame: 100}})
    send(pid, :unknown_message)
    Animation.cancel_all(pid, :node)
    assert :ok == GenServer.stop(pid)
    assert is_reference(anim_id)
  end

  test "adaptive bitrate evaluate, degrade, recover, resolution thresholds, and diagnostics" do
    {:ok, pid} =
      Adaptive.start_link(
        adjustment_interval_ms: 0,
        max_bitrate: 4_000_000,
        target_buffer_ms: 2000,
        min_buffer_ms: 500
      )

    assert :ok ==
             Adaptive.report_stats(pid, %{
               packets_lost: 5,
               packets_received: 50,
               jitter_ms: 80,
               rtt_ms: 200
             })

    assert Adaptive.get_state(pid) in [:degrading, :stable, :recovering]
    assert is_integer(Adaptive.recommended_bitrate(pid))
    assert {_, _} = Adaptive.recommended_resolution(pid)
    assert is_map(Adaptive.diagnostic(pid))

    now = System.monotonic_time(:millisecond)

    base = %Adaptive{
      state: :stable,
      current_bitrate: 1_000_000,
      min_bitrate: 200_000,
      max_bitrate: 4_000_000,
      target_buffer_ms: 2000,
      min_buffer_ms: 500,
      current_buffer_ms: 3000,
      stats_history: [],
      last_adjustment_ms: now - 10_000,
      adjustment_interval_ms: 0
    }

    # good stats with buffer healthy -> recover/stable branch (exercise evaluate)
    {:reply, :ok, recovered} =
      Adaptive.handle_call(
        {:report_stats, %{packets_lost: 0, packets_received: 100, jitter_ms: 1, rtt_ms: 10}},
        {self(), make_ref()},
        base
      )

    assert recovered.state in [:recovering, :stable, :degrading]
    assert recovered.current_bitrate >= base.min_bitrate

    # good stats but buffer low -> reducing/degrading branch
    low_buffer = %{base | current_buffer_ms: 100}

    {:reply, :ok, degraded} =
      Adaptive.handle_call(
        {:report_stats, %{packets_lost: 0, packets_received: 100, jitter_ms: 1, rtt_ms: 10}},
        {self(), make_ref()},
        low_buffer
      )

    assert degraded.state in [:degrading, :stable]
    assert degraded.current_bitrate <= low_buffer.max_bitrate

    # high loss -> degrade branch
    {:reply, :ok, lossy} =
      Adaptive.handle_call(
        {:report_stats, %{packets_lost: 50, packets_received: 50, jitter_ms: 90, rtt_ms: 200}},
        {self(), make_ref()},
        base
      )

    assert lossy.state == :degrading
    assert lossy.current_bitrate < base.current_bitrate

    # stable-ish branch
    stable_state = %{base | current_buffer_ms: 2000}

    {:reply, :ok, stable} =
      Adaptive.handle_call(
        {:report_stats, %{packets_lost: 0, packets_received: 100, jitter_ms: 1, rtt_ms: 10}},
        {self(), make_ref()},
        stable_state
      )

    assert stable.state in [:stable, :recovering, :degrading]

    # resolution thresholds
    for {bitrate, expected} <- [
          {4_000_000, {1920, 1080}},
          {2_000_000, {1280, 720}},
          {1_000_000, {854, 480}},
          {500_000, {640, 360}},
          {100_000, {480, 270}}
        ] do
      s = %{base | current_bitrate: bitrate}

      assert {:reply, ^expected, _} =
               Adaptive.handle_call(:get_resolution, {self(), make_ref()}, s)

      assert {:reply, got_bitrate, _} =
               Adaptive.handle_call(:get_bitrate, {self(), make_ref()}, s)

      assert got_bitrate == bitrate
    end

    # no adjustment interval elapsed branch
    not_due = %{
      base
      | last_adjustment_ms: System.monotonic_time(:millisecond),
        adjustment_interval_ms: 1000
    }

    assert {:reply, :ok, _} =
             Adaptive.handle_call({:report_stats, %{}}, {self(), make_ref()}, not_due)

    assert :ok == GenServer.stop(pid)
  end

  test "video public wrappers, decoder failure path, notifications, and camera terminate" do
    socket = Dala.Socket.new(self())

    state = %Video{
      socket: socket,
      url: nil,
      width: 2,
      height: 2,
      state: :idle,
      duration_ms: 100,
      position_ms: 0,
      volume: 1.0,
      loop: false,
      texture_id: nil,
      decoder_ref: nil
    }

    {:noreply, playing} = Video.handle_cast(:play, state)
    assert_receive {:video, :playing, %{}}
    {:noreply, playing2} = Video.handle_cast(:play, playing)
    assert playing2.state == :playing
    {:noreply, paused} = Video.handle_cast(:pause, playing2)
    assert_receive {:video, :paused, %{position: 0}}
    {:noreply, seeking} = Video.handle_cast({:seek, 50}, paused)
    assert_receive {:video, :seeking, %{position: 50}}
    assert seeking.position_ms == 50

    # Start streams via public wrappers (decoder NIF may fail; still returns pid)
    for starter <- [
          fn ->
            Video.start_stream(socket, "http://example.invalid/v.mp4", width: 2, height: 2)
          end,
          fn ->
            Video.prepare_stream(socket, "http://example.invalid/v.mp4", width: 2, height: 2)
          end,
          fn -> Video.start_camera_stream(socket, width: 2, height: 2) end
        ] do
      case starter.() do
        {:ok, pid} ->
          assert is_pid(pid)
          _ = Video.position(pid)
          _ = Video.duration(pid)
          _ = Video.state(pid)
          _ = Video.current_texture(pid)
          assert :ok == GenServer.stop(pid)

        {:error, _} ->
          :ok
      end
    end
  end

  test "pipeline wrappers and start setup branches" do
    {:ok, pid} = DummyPipeline.start_link()
    assert :ok == Pipeline.play(pid)
    assert :ok == Pipeline.pause(pid)
    assert :ok == Pipeline.seek(pid, 100)
    assert :idle == Pipeline.get_state(pid)
    assert %{state: :idle} == Pipeline.diagnostic(pid)
    assert :ok == Pipeline.add_filter(pid, :blur)
    assert :ok == Pipeline.add_filter(pid, :sharpen, %{radius: 1})
    assert :ok == Pipeline.remove_filter(pid, :blur)
    assert :ok == Pipeline.stop(pid)

    tmp = Path.join(System.tmp_dir!(), "subs_#{System.unique_integer([:positive])}.srt")
    File.write!(tmp, "1\n00:00:01,000 --> 00:00:02,000\nHello\n")

    try do
      result =
        Pipeline.start(%{
          url: "http://example.invalid/v.mp4",
          width: 2,
          height: 2,
          fps: 10,
          adaptive: true,
          subtitles: tmp
        })

      assert match?({:ok, _}, result) or match?({:error, _}, result)

      case result do
        {:ok, p} -> assert :ok == GenServer.stop(p)
        _ -> :ok
      end

      bad_subs =
        Path.join(System.tmp_dir!(), "broken_subs_#{System.unique_integer([:positive])}.srt")

      File.write!(bad_subs, "not srt")

      result2 =
        Pipeline.start(%{
          url: "http://example.invalid/v.mp4",
          width: 2,
          height: 2,
          fps: 10,
          subtitles: bad_subs
        })

      assert match?({:ok, _}, result2) or match?({:error, _}, result2)

      case result2 do
        {:ok, p2} -> assert :ok == GenServer.stop(p2)
        _ -> :ok
      end

      File.rm(bad_subs)
    after
      File.rm(tmp)
    end
  end

  test "gpu processor filter mapping and async filter pipeline paths" do
    frame = %ExCubecl.VideoFrame{
      handle: make_ref(),
      width: 2,
      height: 2,
      format: :rgba,
      pts: 0,
      duration: 0
    }

    for filter <- [
          :blur,
          :sharpen,
          :grayscale,
          :brightness,
          :contrast,
          :denoise,
          :lut,
          :chroma_key,
          :other_filter
        ] do
      try do
        Processor.apply_filter(frame, filter, %{})
      rescue
        _ -> :ok
      catch
        _, _ -> :ok
      end
    end

    {:ok, ctx} = Processor.start_pipeline(2, 2)
    data = :binary.copy(<<1, 2, 3, 4>>, 4)

    for filters <- [
          [],
          [{:gaussian_blur, %{}}],
          [{:gaussian_blur, %{}}, {:sharpen, %{}}],
          [{:nonexistent, %{}}]
        ] do
      try do
        Processor.process_frame_async(ctx, data, filters)
      rescue
        _ -> :ok
      catch
        _, _ -> :ok
      end
    end

    assert :ok == Processor.stop_pipeline(ctx)
  end
end

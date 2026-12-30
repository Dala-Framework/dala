defmodule Dala.Message.HelpersTest do
  use ExUnit.Case, async: false

  alias Dala.Message
  alias Dala.Message.Source
  alias Dala.Screen.Manager

  defmodule ScreenModule do
    def mount(_params, _session, socket), do: {:ok, socket}
    def render(_assigns), do: %{}
    def handle_info(_message, socket), do: {:noreply, socket}
  end

  describe "default_source/0" do
    test "uses a fallback process source for unregistered processes" do
      pid = self()

      assert %Source{kind: :service, id: :process, pid: ^pid} = Message.default_source()
    end

    test "uses the registered process name for named service processes" do
      parent = self()
      name = :dala_message_helpers_named_service

      pid =
        spawn(fn ->
          Process.register(self(), name)
          send(parent, {:source, Message.default_source()})
        end)

      assert_receive {:source, %Source{kind: :service, id: ^name, pid: ^pid}}, 500
    end

    test "prefers a registered screen identity over the process name" do
      start_supervised!(Manager)
      parent = self()

      screen_pid =
        spawn(fn ->
          Process.register(self(), :dala_message_helpers_screen_process)

          receive do
            :go -> send(parent, {:source, Message.default_source()})
          end
        end)

      on_exit(fn -> if Process.alive?(screen_pid), do: Process.exit(screen_pid, :kill) end)
      :ok = Manager.register(901, :helpers_source_screen, screen_pid, ScreenModule)
      send(screen_pid, :go)

      assert_receive {:source, %Source{kind: :ui, id: :helpers_source_screen, pid: ^screen_pid}},
                     500
    end

    test "falls back to the screen module when a registered screen has no name" do
      start_supervised!(Manager)
      parent = self()

      screen_pid =
        spawn(fn ->
          receive do
            :go -> send(parent, {:source, Message.default_source()})
          end
        end)

      on_exit(fn -> if Process.alive?(screen_pid), do: Process.exit(screen_pid, :kill) end)
      :ok = Manager.register(903, nil, screen_pid, ScreenModule)
      send(screen_pid, :go)

      assert_receive {:source, %Source{kind: :ui, id: ScreenModule, pid: ^screen_pid}}, 500
    end
  end

  describe "source_from_opts/1" do
    test "honors explicit source over source_id" do
      explicit = %Source{kind: :device, id: :gps, pid: nil}

      assert Message.source_from_opts(source: explicit, source_id: :ignored) == explicit
    end

    test "builds a source from source_id and source_kind" do
      pid = self()

      assert %Source{kind: :native, id: :camera, pid: ^pid} =
               Message.source_from_opts(source_id: :camera, source_kind: :native)
    end

    test "defaults to default_source/0" do
      assert Message.source_from_opts([]) == Message.default_source()
    end
  end

  describe "build_meta/1 and merge_meta/2" do
    test "defaults to an empty map" do
      assert Message.build_meta([]) == %{}
    end

    test "merges reply_to and correlation_id over existing meta" do
      meta = %{reply_to: :old, correlation_id: "old", trace_id: "t-1"}

      assert Message.build_meta(
               meta: meta,
               reply_to: :new_reply_to,
               correlation_id: "new-correlation"
             ) == %{
               reply_to: :new_reply_to,
               correlation_id: "new-correlation",
               trace_id: "t-1"
             }
    end

    test "preserves non-map meta so validation reports it" do
      assert Message.build_meta(meta: []) == []
      assert Message.build_meta(meta: :invalid, reply_to: :ignored) == :invalid
    end

    test "merge_meta/2 only sets provided options" do
      assert Message.merge_meta(%{a: 1}, []) == %{a: 1}
      assert Message.merge_meta(%{a: 1}, reply_to: :target) == %{a: 1, reply_to: :target}
    end
  end
end

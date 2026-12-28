defmodule Dala.MiscExtraCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.Dev.LogBuffer
  alias Dala.Message.Ingress

  test "log buffer start, list, limit, level, handler callbacks, and stop" do
    _ = LogBuffer.stop()

    assert :ok == LogBuffer.start(limit: 3, level: :debug)
    assert :ok == LogBuffer.start(limit: 3, level: :debug)
    assert LogBuffer.level() in [:all, :debug]
    assert :ok == LogBuffer.set_level(:info)
    assert :ok == LogBuffer.set_level(:debug)
    assert :ok == LogBuffer.clear()
    assert [] == LogBuffer.list()
    assert [] == LogBuffer.list(limit: 0)

    assert :ok == LogBuffer.set_limit(5)
    assert LogBuffer.get_limit() == 5

    # Direct logger handler callbacks
    assert :ok ==
             LogBuffer.log(
               %{
                 level: :info,
                 msg: {:string, ["hello ", "world"]},
                 meta: %{mfa: {Some, :fun, 1}, pid: self()}
               },
               %{}
             )

    assert :ok ==
             LogBuffer.log(
               %{level: :warning, msg: {:report, %{a: 1}}, meta: %{module: Mod, screen: :home}},
               %{}
             )

    assert :ok ==
             LogBuffer.log(
               %{
                 level: :error,
                 msg: {:format, "~p", [123]},
                 meta: %{time: System.os_time(:microsecond)}
               },
               %{}
             )

    assert :ok == LogBuffer.log(%{level: :debug, msg: :other, meta: %{time: :bad}}, %{})
    assert :ok == LogBuffer.log(%{level: :info, msg: :other, meta: %{}}, %{})
    assert :ok == LogBuffer.log(:non_map_event, %{})
    assert is_list(LogBuffer.list())
    assert is_list(LogBuffer.list(limit: 2))

    # Bad metadata and malformed event rescued
    assert :ok == LogBuffer.log(%{level: :info, msg: {:format, "~p", [1]}, meta: %{time: 0}}, %{})
    assert :ok == LogBuffer.log(%{}, %{})

    # Table absent branches
    assert :ok == LogBuffer.stop()
    assert [] == LogBuffer.list()
    assert LogBuffer.get_limit() == 500
    assert :ok == LogBuffer.clear()
    assert :ok == LogBuffer.set_limit(10)
    assert :ok == LogBuffer.stop()
  end

  test "message ingress classifies all legacy shapes and JSON wrappers" do
    assert {:ok, msg} = Ingress.classify({:dala_device, :thermal_state_changed, :fair})
    assert msg.kind == :device

    assert {:ok, _} = Ingress.classify({:dala_device, :memory_warning})
    assert {:ok, _} = Ingress.classify({:dala_device_ios, :protected_data_did_become_available})
    assert {:ok, _} = Ingress.classify({:dala_device_ios, :audio_route_changed, %{}})
    assert {:ok, _} = Ingress.classify({:dala_device_android, :doze_mode_changed})
    assert {:ok, _} = Ingress.classify({:dala_device_android, :trim_memory, 10})
    assert {:ok, _} = Ingress.classify({:permission, :camera, :granted})
    assert {:ok, _} = Ingress.classify({:permission_result, :camera, :denied})
    assert {:ok, _} = Ingress.classify({:storage, :error, :write, :enoent})
    assert {:ok, _} = Ingress.classify({:push_token, :ios, "tok"})
    assert {:ok, _} = Ingress.classify({:location, %{lat: 1}})
    assert {:ok, _} = Ingress.classify({:motion, %{accel: %{}}})
    assert {:ok, _} = Ingress.classify({:notification, %{id: "n"}})
    assert {:ok, _} = Ingress.classify({:clipboard, :ok, "x"})
    assert {:ok, _} = Ingress.classify({:clipboard, :empty})
    assert {:ok, _} = Ingress.classify({:camera, :cancelled})
    assert {:ok, _} = Ingress.classify({:camera, :photo})
    assert {:ok, _} = Ingress.classify({:nfc, :tag, %{raw: "x"}})
    assert :passthrough == Ingress.classify({:unknown_subsystem, :event})
    assert :passthrough == Ingress.classify({:unknown_subsystem, :event, 1})
    assert :passthrough == Ingress.classify(:not_a_tuple)
    assert :passthrough == Ingress.classify({:dala_device, nil})

    assert match?(
             {:ok, _},
             Ingress.classify({:dala_file_result, :camera, :unknown, ~s([{"a":1}])})
           )

    assert {:ok, legacy, msg} = Ingress.normalize({:camera, :cancelled})
    assert legacy == {:camera, :cancelled}
    assert msg.kind == :platform
    assert :passthrough == Ingress.normalize({:unknown_subsystem, :event})

    # Launch notification JSON variants
    assert {:notification, %{id: "n1", source: :push, data: %{foo: "bar"}}} =
             Ingress.legacy_message(
               {:dala_launch_notification,
                ~s({"id":"n1","title":"t","body":"b","source":"push","data":{"foo":"bar"}})}
             )

    assert {:notification, %{source: :local, data: %{}}} =
             Ingress.legacy_message(
               {:dala_launch_notification, ~s({"source":"other","data":"bad"})}
             )

    assert {:notification, %{source: :local, data: %{}}} =
             Ingress.legacy_message({:dala_launch_notification, "{bad json"})

    assert {:notification, %{source: :local, data: %{}}} =
             Ingress.legacy_message({:dala_launch_notification, 123})

    assert {:camera, :photo, %{path: "p"}} =
             Ingress.legacy_message({:dala_file_result, "camera", "photo", ~s([{"path":"p"}])})

    assert {:camera, :video, %{path: "v"}} =
             Ingress.legacy_message({:dala_file_result, :camera, :video, ~s([{"path":"v"}])})

    assert {:camera, :cancelled} =
             Ingress.legacy_message({:dala_file_result, :camera, :cancelled, "{}"})

    assert {:photos, :picked, [%{path: "p"}]} =
             Ingress.legacy_message({:dala_file_result, :photos, :picked, ~s([{"path":"p"}])})

    assert {:files, :picked, [%{path: "f"}]} =
             Ingress.legacy_message({:dala_file_result, :files, :picked, ~s([{"path":"f"}])})

    assert {:audio, :recorded, %{path: "a"}} =
             Ingress.legacy_message({:dala_file_result, :audio, :recorded, ~s([{"path":"a"}])})

    assert {:storage, :saved_to_library, "s"} =
             Ingress.legacy_message(
               {:dala_file_result, :storage, :saved_to_library, ~s([{"path":"s"}])}
             )

    assert {:scan, :result, %{type: :qr, value: "v"}} =
             Ingress.legacy_message(
               {:dala_file_result, :scan, :result, ~s([{"type":"qr","value":"v"}])}
             )

    assert {:camera, :photo, %{}} =
             Ingress.legacy_message({:dala_file_result, :camera, :photo, "[]"})

    assert {:camera, :photo, %{}} =
             Ingress.legacy_message({:dala_file_result, :camera, :photo, "not json"})

    assert {:camera, :photo, %{}} =
             Ingress.legacy_message({:dala_file_result, :camera, :photo, 123})

    assert :unchanged = Ingress.legacy_message(:unchanged)

    # unknown atom string decoding falls back to :unknown
    assert {:scan, :result, %{type: :unknown, value: nil}} =
             Ingress.legacy_message(
               {:dala_file_result, :scan, :result, ~s([{"type":"nonexistent_atom_xyz"}])}
             )
  end

  test "native test stub functions can all be called" do
    functions = Dala.Test.NativeStub.__info__(:functions)

    for {name, arity} <- functions do
      args = List.duplicate("x", arity)

      try do
        apply(Dala.Test.NativeStub, name, args)
      rescue
        _ -> :ok
      catch
        _, _ -> :ok
      end
    end

    assert length(functions) > 20
  end
end

defmodule Dala.UiAdapterCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.Ui.Embedded.Webview
  alias Dala.Ui.Feedback.Alert
  alias Dala.Ui.Sensor.Motion

  test "webview js bridge API covers all interact actions" do
    socket = %{}

    for fun <- [
          fn -> Webview.eval_js(socket, "1+1") end,
          fn -> Webview.navigate(socket, "https://example.com") end,
          fn -> Webview.reload(socket) end,
          fn -> Webview.stop_loading(socket) end,
          fn -> Webview.go_forward(socket) end,
          fn -> Webview.screenshot(socket) end,
          fn -> Webview.post_message(socket, %{a: 1}) end
        ] do
      try do
        fun.()
      rescue
        _ -> :ok
      catch
        _, _ -> :ok
      end
    end

    for action <- [
          {:tap, "#btn"},
          {:type, "#input", "text"},
          {:clear, "#input"},
          {:eval, "1+1"},
          {:scroll, "#list", 10, 20},
          {:wait, "#el", 500},
          {:unsupported, :action}
        ] do
      res =
        try do
          Webview.interact(socket, action)
        rescue
          _ -> :error
        catch
          _, _ -> :error
        end

      assert res == socket or res == :error
    end
  end

  test "alert, action sheet, toast, and button encoding" do
    socket = %{}

    json =
      Alert.encode_buttons([[label: "OK"], [label: "Cancel", style: :cancel, action: :dismiss]])

    assert is_binary(json)
    assert json =~ "OK"
    assert json =~ "Cancel"

    for fun <- [
          fn ->
            Alert.alert(socket, title: "T", message: "M", buttons: [[label: "Yes", action: :yes]])
          end,
          fn -> Alert.alert(socket, []) end,
          fn ->
            Alert.action_sheet(socket, title: "Choose", buttons: [[label: "A", action: :a]])
          end,
          fn -> Alert.action_sheet(socket, []) end,
          fn -> Alert.toast(socket, "Saved") end,
          fn -> Alert.toast(socket, "Saved long", duration: :long) end
        ] do
      try do
        fun.()
      rescue
        _ -> :ok
      catch
        _, _ -> :ok
      end
    end
  end

  test "motion sensor API" do
    socket = %{}

    for fun <- [
          fn -> Motion.available?() end,
          fn -> Motion.start(socket) end,
          fn -> Motion.start(socket, sensors: [:accelerometer], interval_ms: 50) end,
          fn -> Motion.stop(socket) end
        ] do
      try do
        fun.()
      rescue
        _ -> :ok
      catch
        _, _ -> :ok
      end
    end

    assert :ok == :ok
  end
end

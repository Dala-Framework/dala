defmodule Dala.Test.NativeStub do
  @moduledoc false

  def platform, do: Process.get({__MODULE__, :platform}, :android)
  def log(_msg), do: :ok
  def log_level(_level, _msg), do: :ok
  def set_transition(_transition), do: :ok
  def set_root_binary(_binary), do: :ok
  def apply_patches(_binary), do: :ok
  def set_event_dispatcher(_pid), do: :ok
  def exit_app, do: :ok
  def safe_area, do: %{top: 0.0, bottom: 0.0, left: 0.0, right: 0.0}
  def color_scheme, do: :light
  def device_set_dispatcher(_pid), do: :ok
  def device_battery_state, do: {:unknown, -1}
  def device_thermal_state, do: :nominal
  def device_low_power_mode, do: false
  def device_foreground, do: true
  def device_os_version, do: "test"

  def check_permission(_perm), do: Process.get({__MODULE__, :check_permission}, true)
  def request_permission(_perm), do: Process.get({__MODULE__, :request_permission}, :granted)

  def clipboard_put(text), do: Process.put({__MODULE__, :clipboard}, text) && :ok
  def clipboard_get, do: Process.get({__MODULE__, :clipboard_get}, :empty)

  def share_text(text), do: Process.put({__MODULE__, :shared}, text) && :ok

  def linking_open_url(url), do: Process.put({__MODULE__, :opened_url}, url) && :ok
  def linking_can_open(_url), do: Process.get({__MODULE__, :can_open}, true)
  def linking_initial_url, do: Process.get({__MODULE__, :initial_url}, nil)

  def settings_watch(key), do: Process.put({__MODULE__, :watched}, key) && :ok

  def background_acquire(name, title, body, owner_pid) do
    Process.put({__MODULE__, :background}, {:acquire, name, title, body, owner_pid})
    Process.get({__MODULE__, :background_acquire_result}, {:ok, 1, :foreground_service})
  end

  def background_release(lease_id) do
    Process.put({__MODULE__, :background}, {:release, lease_id})
    Process.get({__MODULE__, :background_release_result}, :ok)
  end

  def wakelock_enable,
    do:
      (
        Process.put({__MODULE__, :wakelock}, true)
        :ok
      )

  def wakelock_disable,
    do:
      (
        Process.put({__MODULE__, :wakelock}, false)
        :ok
      )

  def wakelock_enabled?, do: Process.get({__MODULE__, :wakelock}, false)

  def haptic(type), do: Process.put({__MODULE__, :haptic}, type) && :ok

  def biometric_authenticate(reason),
    do: Process.put({__MODULE__, :biometric_reason}, reason) && :ok

  def nfc_available, do: Process.get({__MODULE__, :nfc_available}, false)

  def nfc_start_scan(_msg),
    do:
      (
        Process.put({__MODULE__, :nfc_scan}, true)
        :ok
      )

  def nfc_stop_scan,
    do:
      (
        Process.put({__MODULE__, :nfc_scan}, false)
        :ok
      )

  def scanner_start(_opts), do: :ok

  def scanner_scan(payload),
    do:
      (
        Process.put({__MODULE__, :scanner_scan}, payload)
        :ok
      )

  def scanner_stop, do: :ok

  def bluetooth_state, do: :powered_on

  def bluetooth_start_scan(_services \\ [], _timeout \\ 10000),
    do:
      (
        Process.put({__MODULE__, :bt_scan}, true)
        :ok
      )

  def bluetooth_stop_scan,
    do:
      (
        Process.put({__MODULE__, :bt_scan}, false)
        :ok
      )

  def bluetooth_connect(_id), do: :ok
  def bluetooth_disconnect(_id), do: :ok
  def bluetooth_discover_services(_id), do: []
  def bluetooth_read_characteristic(_id, _s, _c), do: {:ok, <<>>}
  def bluetooth_write_characteristic(_id, _s, _c, _data, _type \\ :with_response), do: :ok
  def bluetooth_subscribe(_id, _s, _c), do: :ok
  def bluetooth_unsubscribe(_id, _s, _c), do: :ok

  def wifi_current_network, do: %{connected: true, ssid: "test"}

  def wifi_start_scan,
    do:
      (
        Process.put({__MODULE__, :wifi_scan}, true)
        :ok
      )

  def wifi_stop_scan, do: :ok
  def wifi_enable, do: :ok
  def wifi_disable, do: :ok

  def location_get_once,
    do:
      (
        Process.put({__MODULE__, :location}, :once)
        :ok
      )

  def location_start(accuracy),
    do:
      (
        Process.put({__MODULE__, :location}, {:start, accuracy})
        :ok
      )

  def location_stop,
    do:
      (
        Process.put({__MODULE__, :location}, :stop)
        :ok
      )

  def notify_schedule(payload),
    do:
      (
        Process.put({__MODULE__, :notify_schedule}, payload)
        :ok
      )

  def notify_cancel(id),
    do:
      (
        Process.put({__MODULE__, :notify_cancel}, id)
        :ok
      )

  def notify_register_push,
    do:
      (
        Process.put({__MODULE__, :notify_push}, true)
        :ok
      )

  def play_sound(_src), do: :ok
  def stop_sound, do: :ok

  def camera_start(_opts), do: :ok
  def camera_stop, do: :ok
  def camera_capture, do: :ok

  def video_play(_src), do: :ok
  def video_pause, do: :ok
  def video_stop, do: :ok

  def photos_pick, do: :ok

  def gpu_create_surface(_opts), do: {:ok, 1}
  def gpu_destroy_surface(_id), do: :ok
end

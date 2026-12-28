defmodule Dala.Wakelock do
  @moduledoc """
  Screen wakelock — keep the device screen on.

  Mirrors the `wakelock_plus` Flutter plugin API. No special permissions
  required on either platform.

  ## Usage

      # Keep the screen on
      Dala.Wakelock.enable()

      # Let the screen turn off again
      Dala.Wakelock.disable()

      # Toggle based on a boolean
      Dala.Wakelock.toggle(enable: true)

      # Check current state
      if Dala.Wakelock.enabled?(), do: ...

  ## Platform details

  - **iOS** — sets `UIApplication.sharedApplication.idleTimerDisabled`.
  - **Android** — sets `WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON`
    on the main Activity's window.

  No permissions are needed because this is a *screen* wakelock, not a
  partial (CPU) wakelock that would keep the app alive in the background.
  """

  @doc """
  Enable the screen wakelock. The device screen will stay on until
  `disable/0` is called.
  """
  @spec enable(module()) :: :ok
  def enable(native \\ default_native()) do
    native.wakelock_enable()
  end

  @doc """
  Disable the screen wakelock. The screen will be allowed to turn off
  normally.
  """
  @spec disable(module()) :: :ok
  def disable(native \\ default_native()) do
    native.wakelock_disable()
  end

  @doc """
  Toggle the wakelock on or off.

      Dala.Wakelock.toggle(enable: true)   # enable
      Dala.Wakelock.toggle(enable: false)  # disable
  """
  @spec toggle(keyword()) :: :ok
  def toggle(opts) when is_list(opts), do: toggle(opts, Dala.Platform.Native)
  @spec toggle(keyword(), module()) :: :ok
  def toggle([enable: true], native), do: enable(native)
  def toggle([enable: false], native), do: disable(native)

  @doc """
  Returns `true` if the screen wakelock is currently enabled.
  """
  @spec enabled?(module()) :: boolean()
  def enabled?(native \\ default_native()) do
    native.wakelock_enabled?()
  end

  defp default_native, do: Application.get_env(:dala, :native_module, Dala.Platform.Native)
end

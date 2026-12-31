defmodule Dala.ML.Burn.Mobile do
  @compile {:no_warn_undefined, [ExBurn.Mobile]}

  @moduledoc """
  Mobile runtime diagnostics and configuration helpers for ExBurn/Burn in Dala.

  Wraps `ExBurn.Mobile` (ExBurn 0.8.0+) to expose platform/arch detection,
  target-triple resolution, NIF diagnostics, capability flags, and
  memory-conscious serving defaults for iOS/Android runtimes.

  ## Notes

  - Platform/arch/mobile inspection returns safe values on unrecognized runtimes.
  - `diagnostics/0` never raises when the NIF is unavailable or target resolution fails.
  - `target_triple/0` returns `{:ok, triple}` or a structured error.
  - Tensor storage in ExBurn remains f32-only; quantization is value rounding only.
  """

  @type platform :: :ios | :android | :desktop | :other
  @type arch :: :aarch64 | :x86_64 | :x86 | :arm | :other

  @mobile_serving_options [
    batch_size: 8,
    batch_timeout: 50,
    partitions: 1,
    padding: false
  ]

  @doc """
  Returns `true` when `ExBurn.Mobile` is available.
  """
  @spec available?() :: boolean()
  def available?, do: Code.ensure_loaded?(ExBurn.Mobile)

  @doc """
  Returns the runtime platform (`:ios`, `:android`, `:desktop`, or `:other`).
  """
  @spec platform() :: platform()
  def platform do
    if available?(), do: ExBurn.Mobile.platform(), else: :other
  end

  @doc """
  Returns the runtime CPU architecture.
  """
  @spec arch() :: arch()
  def arch do
    if available?(), do: ExBurn.Mobile.arch(), else: :other
  end

  @doc """
  Returns whether the runtime platform is iOS or Android.
  """
  @spec mobile?() :: boolean()
  def mobile? do
    if available?(), do: ExBurn.Mobile.mobile?(), else: false
  end

  @doc """
  Resolves the canonical Rust target triple for the current runtime.

  Returns `{:ok, target}` or `{:error, reason}`. When ExBurn.Mobile is
  unavailable, returns `{:error, :ex_burn_mobile_unavailable}`.
  """
  @spec target_triple() :: {:ok, String.t()} | {:error, term()}
  def target_triple do
    if available?() do
      ExBurn.Mobile.target_triple()
    else
      {:error, :ex_burn_mobile_unavailable}
    end
  end

  @doc """
  Returns precision/storage capability flags for ExBurn mobile runtimes.
  """
  @spec capabilities() :: map()
  def capabilities do
    if available?() do
      ExBurn.Mobile.capabilities()
    else
      %{
        storage_dtypes: [:f32],
        reduced_precision_storage?: false,
        quantization: :value_rounding_only
      }
    end
  end

  @doc """
  Returns recommended serving options for memory-constrained mobile devices.
  """
  @spec serving_options() :: keyword()
  def serving_options do
    if available?(), do: ExBurn.Mobile.serving_options(), else: @mobile_serving_options
  end

  @doc """
  Returns a diagnostics report for ExBurn mobile runtime support.

  Never raises when the NIF is unavailable or target resolution fails.
  """
  @spec diagnostics() :: map()
  def diagnostics do
    if available?() do
      ExBurn.Mobile.diagnostics()
    else
      %{
        platform: :other,
        arch: :other,
        target: nil,
        target_error: :ex_burn_mobile_unavailable,
        mobile?: false,
        nif_loaded?: false,
        nif_source: nil,
        nif_path: nil,
        nif_error: "ExBurn.Mobile unavailable",
        device_info: nil,
        capabilities: capabilities(),
        serving_options: serving_options()
      }
    end
  end
end

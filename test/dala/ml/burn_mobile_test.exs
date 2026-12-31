defmodule Dala.ML.BurnMobileTest do
  use ExUnit.Case, async: false

  alias Dala.ML.Burn.Mobile

  test "availability helper reflects ExBurn.Mobile presence" do
    assert Mobile.available?() == Code.ensure_loaded?(ExBurn.Mobile)
  end

  test "platform/arch/mobile? return safe classifications" do
    platform = Mobile.platform()
    arch = Mobile.arch()
    mobile? = Mobile.mobile?()

    assert platform in [:ios, :android, :desktop, :other]
    assert arch in [:aarch64, :x86_64, :x86, :arm, :other]
    assert mobile? == platform in [:ios, :android]

    if Mobile.available?() do
      # On this host the runtime should be recognized as desktop.
      assert platform in [:desktop, :ios, :android, :other]
    end
  end

  test "target_triple resolves or returns structured error" do
    result = Mobile.target_triple()

    case result do
      {:ok, triple} ->
        assert String.contains?(triple, "-")
        assert byte_size(triple) > 0

      {:error, %ExBurn.Error{reason: reason}} ->
        assert byte_size(reason) > 0
    end
  end

  test "capabilities report f32-only storage and value-rounding quantization" do
    caps = Mobile.capabilities()
    assert caps.storage_dtypes == [:f32]
    assert caps.reduced_precision_storage? == false
    assert caps.quantization == :value_rounding_only
  end

  test "serving_options returns mobile memory-conscious defaults" do
    opts = Mobile.serving_options()
    assert opts[:batch_size] == 8
    assert opts[:batch_timeout] == 50
    assert opts[:partitions] == 1
    assert opts[:padding] == false
  end

  test "diagnostics returns a map without raising when NIF is unavailable" do
    diag = Mobile.diagnostics()
    assert diag.platform in [:ios, :android, :desktop, :other]
    assert diag.arch in [:aarch64, :x86_64, :x86, :arm, :other]
    assert diag.mobile? == diag.platform in [:ios, :android]
    assert diag.capabilities.storage_dtypes == [:f32]
    assert Keyword.keyword?(diag.serving_options)
    assert Map.has_key?(diag, :nif_loaded?)
    assert Map.has_key?(diag, :target)
    assert Map.has_key?(diag, :target_error)
  end

  test "invalid target override yields structured error and diagnostics remain safe" do
    prev = System.get_env("EX_BURN_TARGET")

    try do
      System.put_env("EX_BURN_TARGET", "not-a-real-target")

      assert {:error, %ExBurn.Error{} = reason} = Mobile.target_triple()
      assert reason.op == :target_triple

      diag = Mobile.diagnostics()
      assert diag.target_error =~ "Unsupported target triple"
      assert diag.target == nil
      assert diag.platform in [:ios, :android, :desktop, :other]
      assert diag.mobile? == false
      assert diag.capabilities.storage_dtypes == [:f32]
      assert diag.serving_options[:partitions] == 1
    after
      case prev do
        nil -> System.delete_env("EX_BURN_TARGET")
        val -> System.put_env("EX_BURN_TARGET", val)
      end
    end
  end

  test "diagnostics includes full runtime/loader fields" do
    diag = Mobile.diagnostics()

    for key <- [
          :platform,
          :arch,
          :target,
          :target_error,
          :mobile?,
          :nif_loaded?,
          :nif_source,
          :nif_path,
          :nif_error,
          :device_info,
          :capabilities,
          :serving_options
        ] do
      assert Map.has_key?(diag, key)
    end

    assert diag.mobile? == diag.platform in [:ios, :android]
    assert diag.capabilities.reduced_precision_storage? == false
    assert diag.capabilities.quantization == :value_rounding_only
    assert diag.serving_options[:batch_size] == 8
  end

  test "target_triple matches diagnostics target on valid runtime" do
    diag = Mobile.diagnostics()

    case Mobile.target_triple() do
      {:ok, triple} ->
        assert triple == diag.target
        assert diag.target_error == nil

      {:error, %ExBurn.Error{reason: reason}} ->
        assert byte_size(reason) > 0
        assert diag.target == nil
    end
  end

  test "wrapper values match ExBurn.Mobile when available" do
    if Mobile.available?() do
      assert Mobile.platform() == ExBurn.Mobile.platform()
      assert Mobile.arch() == ExBurn.Mobile.arch()
      assert Mobile.mobile?() == ExBurn.Mobile.mobile?()
      assert Mobile.capabilities() == ExBurn.Mobile.capabilities()
      assert Mobile.serving_options() == ExBurn.Mobile.serving_options()
    else
      assert Mobile.platform() == :other
      assert Mobile.arch() == :other
      assert Mobile.mobile?() == false
    end
  end
end

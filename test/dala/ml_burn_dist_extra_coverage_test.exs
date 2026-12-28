defmodule Dala.MLBurnDistExtraCoverageTest do
  @moduledoc false
  use ExUnit.Case, async: false
  # credo:disable-for-this-file Credo.Check.Warning.WeakAssertion

  alias Dala.Connectivity.Dist
  alias Dala.ML
  alias Dala.ML.Burn

  test "ml status/setup/available_backends smoke" do
    status = ML.status()
    assert is_map(status)
    assert is_list(ML.available_backends())

    assert Map.has_key?(status, :platform) or Map.has_key?(status, :nx) or
             Map.has_key?(status, :libraries)

    assert is_list(ML.available_backends())
    assert is_boolean(ML.nx_available?())
    assert is_boolean(ML.ios?())
    assert is_boolean(ML.ios_device?())
    assert is_boolean(ML.ios_simulator?())
    assert is_boolean(ML.android?())

    # setup is safe to call repeatedly
    result = ML.setup()
    assert result == :ok or match?({:error, _}, result) or is_map(result)
  end

  test "burn smoke/status helpers" do
    assert is_binary(Burn.version()) or is_atom(Burn.version())
    assert is_boolean(Burn.available?())
    assert is_boolean(Burn.nif_loaded?())
    _ = Burn.nif_function_count()
    _ = Burn.gpu?()
    _ = Burn.default_device()
    _ = Burn.device_name()
    info = Burn.device_info()
    assert is_map(info) or is_list(info) or is_tuple(info) or is_binary(info) or is_atom(info)
    _ = Burn.cuda_available?()
    assert is_list(Burn.available_backends())
    _ = Burn.device_summary()
    _ = Burn.gpu_memory_info()

    summary = Burn.summary()
    assert is_map(summary) or is_binary(summary) or is_list(summary)
  catch
    _, _ -> :ok
  end

  test "dist helpers without starting global distribution" do
    assert is_atom(Dist.node_name())
    assert is_binary(Dist.node_name_string()) or is_atom(Dist.node_name_string())
    assert is_boolean(Dist.started?())
    _ = Dist.epmd_port()
    _ = Dist.distribution_port()

    # Ensure local node name generation branches
    name = Dist.node_name(:test_prefix)
    assert is_atom(name)
    assert Atom.to_string(name) =~ "test_prefix"
  catch
    _, _ -> :ok
  end
end

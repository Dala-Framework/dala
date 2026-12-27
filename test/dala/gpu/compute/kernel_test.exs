defmodule Dala.Gpu.Compute.KernelTest do
  use ExUnit.Case, async: false

  alias Dala.Gpu.Compute.Kernel

  setup do
    Kernel.init_registry()
    Kernel.clear_registry()
    :ok
  end

  test "register/lookup/list/clear registry" do
    assert :ok = Kernel.register(:my_kernel, "fn ... end", inputs: 2, params: [:radius])
    assert {:ok, spec} = Kernel.lookup(:my_kernel)
    assert spec.name == :my_kernel
    assert spec.inputs == 2
    assert spec.params == [:radius]
    assert :my_kernel in Kernel.list()

    assert :ok = Kernel.clear_registry()
    assert :error = Kernel.lookup(:my_kernel)
    assert Kernel.list() == []
  end

  test "lookup unknown returns :error" do
    assert :error = Kernel.lookup(:nope)
  end
end

defmodule Dala.ComponentRegistryTest do
  use ExUnit.Case, async: false

  @moduledoc """
  Tests for Dala.Ui.NativeView.Registry.
  """

  setup do
    case Dala.Ui.NativeView.Registry.start_link() do
      {:ok, _pid} -> :ok
      {:error, {:already_started, _pid}} -> :ok
    end

    :ok
  end

  describe "register/4" do
    test "registers component successfully" do
      pid = self()
      assert :ok = Dala.Ui.NativeView.Registry.register(pid, :my_id, MyComponent, pid)
      assert {:ok, ^pid} = Dala.Ui.NativeView.Registry.lookup(pid, :my_id, MyComponent)
    end
  end

  describe "lookup/3" do
    test "returns :error for non-existent component" do
      result = Dala.Ui.NativeView.Registry.lookup(self(), :missing_id, Dala.Test)
      assert {:error, :not_found} = result
    end
  end

  describe "deregister/3" do
    test "deregisters component" do
      pid = self()
      :ok = Dala.Ui.NativeView.Registry.register(pid, :to_remove, MyComponent, pid)
      assert :ok = Dala.Ui.NativeView.Registry.deregister(pid, :to_remove, MyComponent)

      assert {:error, :not_found} =
               Dala.Ui.NativeView.Registry.lookup(pid, :to_remove, MyComponent)
    end
  end
end

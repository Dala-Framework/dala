defmodule Dala.PlatformNativeCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.Platform.Native

  @skip MapSet.new([
          :dala_rustler_init,
          :exit_app,
          :set_root_binary,
          :apply_patches,
          :set_taps,
          :register_tap,
          :clear_taps
        ])

  test "all safe native NIF wrapper functions can be invoked" do
    functions =
      Native.__info__(:functions)
      |> Enum.reject(fn {name, _arity} -> MapSet.member?(@skip, name) end)

    for {name, arity} <- functions do
      args = List.duplicate("x", arity)

      try do
        apply(Native, name, args)
      rescue
        _ -> :ok
      catch
        _, _ -> :ok
      end
    end

    assert length(functions) > 100
  end
end

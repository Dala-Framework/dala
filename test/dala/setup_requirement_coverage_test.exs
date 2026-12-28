defmodule Dala.SetupRequirementCoverageTest do
  use ExUnit.Case, async: true

  alias Dala.Setup.Requirement

  test "evaluate normalizes all check result forms" do
    cases = [
      {fn _ -> :ok end, :ok, nil, nil},
      {fn _ -> true end, :ok, nil, nil},
      {fn _ -> {:ok, "fine"} end, :ok, "fine", nil},
      {fn _ -> {:ok, 123} end, :ok, "123", nil},
      {fn _ -> false end, :missing, "requirement not met", "fix me"},
      {fn _ -> {:missing, "absent"} end, :missing, "absent", "fix me"},
      {fn _ -> {:missing, "absent", "custom fix"} end, :missing, "absent", "custom fix"},
      {fn _ -> {:unsupported, "nope"} end, :unsupported, "nope", nil},
      {fn _ -> {:error, "boom"} end, :error, "boom", "fix me"},
      {fn _ -> {:error, "boom", "custom"} end, :error, "boom", "custom"},
      {fn _ -> {:error, %{a: 1}} end, :error, "%{a: 1}", "fix me"},
      {fn _ -> {:error, nil} end, :error, nil, "fix me"},
      {fn _ -> :unexpected end, :error, "unexpected check result: :unexpected", "fix me"},
      {fn _ -> raise "raised" end, :error, "raised", "fix me"},
      {fn _ -> throw(:thrown) end, :error, "throw: :thrown", "fix me"},
      {fn _ -> exit(:exited) end, :error, "exit: :exited", "fix me"}
    ]

    for {{check, expected_status, expected_detail, expected_fix}, idx} <- Enum.with_index(cases) do
      req = Requirement.new(:"req_#{idx}", :feature, :ios, :project, "desc", "fix me", check)
      result = Requirement.evaluate(req, %{})

      assert result.status == expected_status
      assert result.detail == expected_detail
      assert result.fix == expected_fix
      assert result.id == :"req_#{idx}"
      assert result.feature == :feature
      assert result.platform == :ios
      assert result.scope == :project
    end
  end

  test "apply handles all result shapes and failures" do
    manual = Requirement.new(:manual, :f, :ios, :project, "d", "do it", fn _ -> :ok end)
    assert {:error, "do it"} == Requirement.apply(manual, %{})

    manual_nil = Requirement.new(:manual_nil, :f, :ios, :project, "d", nil, fn _ -> :ok end)
    assert {:error, "manual fix required"} == Requirement.apply(manual_nil, %{})

    ok_fn = Requirement.new(:ok, :f, :ios, :project, "d", nil, fn _ -> :ok end, fn _ -> :ok end)
    assert :ok == Requirement.apply(ok_fn, %{})

    ok_msg =
      Requirement.new(:ok_msg, :f, :ios, :project, "d", nil, fn _ -> :ok end, fn _ ->
        {:ok, "done"}
      end)

    assert :ok == Requirement.apply(ok_msg, %{})

    err_fn =
      Requirement.new(:err, :f, :ios, :project, "d", nil, fn _ -> :ok end, fn _ ->
        {:error, :bad}
      end)

    assert {:error, :bad} == Requirement.apply(err_fn, %{})

    other_fn =
      Requirement.new(:other, :f, :ios, :project, "d", nil, fn _ -> :ok end, fn _ -> :weird end)

    assert {:error, "unexpected apply result: :weird"} == Requirement.apply(other_fn, %{})

    raise_fn =
      Requirement.new(:raise, :f, :ios, :project, "d", nil, fn _ -> :ok end, fn _ ->
        raise "oops"
      end)

    assert {:error, "oops"} == Requirement.apply(raise_fn, %{})

    throw_fn =
      Requirement.new(:throw, :f, :ios, :project, "d", nil, fn _ -> :ok end, fn _ ->
        throw(:oops)
      end)

    assert {:error, "throw: :oops"} == Requirement.apply(throw_fn, %{})

    catch_fn =
      Requirement.new(:catch, :f, :ios, :project, "d", nil, fn _ -> :ok end, fn _ ->
        :erlang.error(:badarg)
      end)

    assert match?({:error, _}, Requirement.apply(catch_fn, %{}))
  end
end

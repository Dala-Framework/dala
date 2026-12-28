defmodule VerifyApp.RoundsTest do
  use ExUnit.Case, async: false

  alias VerifyApp.{DB, Rounds}

  setup do
    dir =
      Path.join(
        System.tmp_dir!(),
        "verify_app_rounds_#{System.unique_integer([:positive, :monotonic])}"
      )

    File.rm_rf!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    {:ok, dir: dir}
  end

  test "stores rounds newest-first and persists across DB restart", %{dir: dir} do
    {:ok, pid} = DB.start_link(data_dir: dir)
    assert {:ok, 1} = Rounds.add("rock", "scissors", "win")
    assert {:ok, 2} = Rounds.add("paper", "paper", "draw")
    assert {:ok, 3} = Rounds.add("scissors", "rock", "loss")

    assert [%VerifyApp.Round{user_choice: "scissors"}, %VerifyApp.Round{user_choice: "paper"}, %VerifyApp.Round{user_choice: "rock"}] = Rounds.list()

    GenServer.stop(pid)
    assert {:ok, restarted} = DB.start_link(data_dir: dir)
    on_exit(fn -> if Process.alive?(restarted), do: GenServer.stop(restarted) end)

    assert [
             %VerifyApp.Round{user_choice: "scissors", computer_choice: "rock", result: "loss"},
             %VerifyApp.Round{user_choice: "paper", computer_choice: "paper", result: "draw"},
             %VerifyApp.Round{user_choice: "rock", computer_choice: "scissors", result: "win"}
           ] = Rounds.list()

    assert {:ok, 4} = Rounds.add("rock", "paper", "loss")
    assert [%VerifyApp.Round{user_choice: "rock", result: "loss"} | _] = Rounds.list()
  end
end

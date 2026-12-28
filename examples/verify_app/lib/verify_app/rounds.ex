defmodule VerifyApp.Rounds do
  @moduledoc "CubDB-backed Rock Paper Scissors round history."

  alias VerifyApp.{DB, Round}

  @counter_key :next_round_id

  def add(user_choice, computer_choice, result) do
    round = %Round{
      user_choice: user_choice,
      computer_choice: computer_choice,
      result: result,
      inserted_at: NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)
    }

    id =
      CubDB.transaction(DB, fn tx ->
        id = (CubDB.Tx.get(tx, @counter_key) || 0) + 1

        tx =
          tx
          |> CubDB.Tx.put(@counter_key, id)
          |> CubDB.Tx.put({:rounds, id}, round)

        {:commit, tx, id}
      end)

    {:ok, id}
  end

  def list do
    DB
    |> CubDB.select(min_key: {:rounds, 0}, max_key: {:rounds, nil}, reverse: true)
    |> Enum.map(fn {_key, round} -> round end)
  end
end

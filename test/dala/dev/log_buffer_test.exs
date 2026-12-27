defmodule Dala.Dev.LogBufferTest do
  use ExUnit.Case, async: false

  require Logger

  alias Dala.Dev.LogBuffer

  setup do
    LogBuffer.stop()
    LogBuffer.start(limit: 3)
    LogBuffer.clear()

    on_exit(fn -> LogBuffer.stop() end)
    :ok
  end

  test "returns buffered entries in chronological order with timestamp, level, and message" do
    Logger.info("first log")
    Logger.warning("second log")
    Logger.flush()

    entries = LogBuffer.list()

    assert length(entries) >= 2
    messages = Enum.map(entries, & &1.message)
    assert "first log" in messages
    assert "second log" in messages

    assert Enum.find_index(messages, &(&1 == "first log")) <
             Enum.find_index(messages, &(&1 == "second log"))

    entry = Enum.find(entries, &(&1.message == "first log"))
    assert %DateTime{} = entry.timestamp
    assert entry.level in [:info, :notice]
    assert entry.message == "first log"
  end

  test "keeps only the most recent entries up to the limit" do
    Logger.info("one")
    Logger.info("two")
    Logger.info("three")
    Logger.info("four")
    Logger.flush()

    entries = LogBuffer.list()
    messages = Enum.map(entries, & &1.message)

    refute "one" in messages
    assert "two" in messages
    assert "three" in messages
    assert "four" in messages
    assert length(messages) == 3
  end

  test "set_level/get_level controls dev log buffer filtering" do
    assert :ok = LogBuffer.set_level(:warning)
    assert LogBuffer.level() == :warning
    LogBuffer.clear()

    Logger.info("info should be filtered")
    Logger.warning("warning should remain")
    Logger.flush()

    messages = LogBuffer.list() |> Enum.map(& &1.message)

    refute "info should be filtered" in messages
    assert "warning should remain" in messages
  end

  test "logs can be queried through the runtime interface on a running node context" do
    LogBuffer.clear()
    Logger.info("remote visible log")
    Logger.flush()

    entries = Dala.Test.logs(Node.self())
    assert Enum.any?(entries, &(&1.message == "remote visible log"))

    assert :ok = Dala.Test.set_log_level(Node.self(), :error)
    assert Dala.Test.log_level(Node.self()) == :error
    assert :ok = Dala.Test.clear_logs(Node.self())
    assert Dala.Test.logs(Node.self()) == []
  end
end

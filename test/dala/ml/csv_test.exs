defmodule Dala.ML.CSV.Test do
  use ExUnit.Case, async: true

  alias Dala.ML.CSV

  test "parses simple CSV with header and rows" do
    assert {:ok, %{headers: ["name", "age"], rows: [["alice", "30"], ["bob", "25"]]}} =
             CSV.parse("name,age\nalice,30\nbob,25\n")
  end

  test "parses quoted fields containing commas" do
    assert {:ok, %{headers: ["city"], rows: [["Paris, France"]]}} =
             CSV.parse("city\n\"Paris, France\"\n")
  end

  test "parses escaped quotes inside quoted fields" do
    assert {:ok, %{headers: ["quote"], rows: [["She said \"hi\""]]}} =
             CSV.parse("quote\n\"She said \"\"hi\"\"\"\n")
  end

  test "parses multiline quoted fields" do
    assert {:ok, %{headers: ["note", "id"], rows: [["line one\nline two", "1"]]}} =
             CSV.parse("note,id\n\"line one\nline two\",1\n")
  end

  test "handles CRLF line endings" do
    assert {:ok, %{headers: ["a", "b"], rows: [["1", "2"], ["3", "4"]]}} =
             CSV.parse("a,b\r\n1,2\r\n3,4\r\n")
  end

  test "skips blank lines" do
    assert {:ok, %{headers: ["a"], rows: [["1"], ["2"]]}} =
             CSV.parse("a\n\n1\n\n2\n")
  end

  test "keeps trailing empty fields" do
    assert {:ok, %{headers: ["a", "b"], rows: [["1", ""]]}} =
             CSV.parse("a,b\n1,\n")
  end

  test "returns an error for empty input" do
    assert {:error, reason} = CSV.parse("")
    assert reason =~ "missing header row"
  end

  test "returns an error when input only contains blank lines" do
    assert {:error, reason} = CSV.parse("\n\n")
    assert reason =~ "missing header row"
  end

  test "returns an error for an all-empty header row" do
    assert {:error, reason} = CSV.parse(",,\n1,2,3\n")
    assert reason =~ "missing header row"
  end

  test "returns an error for unterminated quoted field" do
    assert {:error, reason} = CSV.parse("a,b\n\"unterminated,1\n")
    assert reason =~ "unterminated quoted field"
    assert reason =~ "line 2"
  end

  test "returns an error with row and line numbers for field-count mismatch" do
    assert {:error, reason} = CSV.parse("a,b\n1,2\n3\n")
    assert reason =~ "row 3"
    assert reason =~ "line 3"
    assert reason =~ "expected 2"
  end

  test "returns an error for unexpected characters after a closing quote" do
    assert {:error, reason} = CSV.parse("a\n\"x\"y\n")
    assert reason =~ "after closing quote"
    assert reason =~ "line 2"
  end
end

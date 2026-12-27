defmodule Dala.ML.CSV do
  @moduledoc """
  Minimal CSV parser for Dala ML data ingestion.

  Requires a header row and supports quoted fields with embedded commas,
  embedded newlines, escaped quotes (`""`), and LF/CRLF line endings.

  Returns `{:ok, %{headers: headers, rows: rows}}` or `{:error, reason}`.
  """

  @type parsed :: %{headers: [String.t()], rows: [[String.t()]]}

  @spec parse(binary(), keyword()) :: {:ok, parsed()} | {:error, String.t()}
  def parse(input, opts \\ []) when is_binary(input) do
    separator = Keyword.get(opts, :separator, ?,)

    state = %{
      rows: [],
      fields: [],
      field: [],
      in_quotes: false,
      after_quote: false,
      field_started: false,
      row_started: false,
      line: 1,
      row_line: 1,
      quote_line: nil
    }

    case do_parse(input, separator, state) do
      {:ok, final_state} -> finalize(final_state)
      {:error, _} = error -> error
    end
  end

  # ── Parser states ────────────────────────────────────────────────

  defp do_parse(<<>>, _separator, state), do: {:ok, state}

  defp do_parse(input, separator, %{in_quotes: true} = state) do
    parse_quoted(input, separator, state)
  end

  defp do_parse(input, separator, %{after_quote: true} = state) do
    parse_after_quote(input, separator, state)
  end

  defp do_parse(input, separator, state) do
    parse_unquoted(input, separator, state)
  end

  defp parse_quoted(<<?", ?", rest::binary>>, separator, state) do
    do_parse(rest, separator, append_byte(state, ?"))
  end

  defp parse_quoted(<<?", rest::binary>>, separator, state) do
    do_parse(rest, separator, %{state | in_quotes: false, after_quote: true})
  end

  defp parse_quoted(<<?\r, ?\n, rest::binary>>, separator, state) do
    do_parse(rest, separator, append_newline(state))
  end

  defp parse_quoted(<<?\n, rest::binary>>, separator, state) do
    do_parse(rest, separator, append_newline(state))
  end

  defp parse_quoted(<<?\r, rest::binary>>, separator, state) do
    do_parse(rest, separator, append_newline(state))
  end

  defp parse_quoted(<<byte, rest::binary>>, separator, state) do
    do_parse(rest, separator, append_byte(state, byte))
  end

  defp parse_after_quote(<<?\r, ?\n, rest::binary>>, separator, state) do
    finish_row(rest, separator, state, state.line + 1)
  end

  defp parse_after_quote(<<?\n, rest::binary>>, separator, state) do
    finish_row(rest, separator, state, state.line + 1)
  end

  defp parse_after_quote(<<?\r, rest::binary>>, separator, state) do
    finish_row(rest, separator, state, state.line + 1)
  end

  defp parse_after_quote(<<byte, rest::binary>>, separator, state) when byte == separator do
    state = state |> end_field() |> Map.put(:after_quote, false)
    do_parse(rest, separator, state)
  end

  defp parse_after_quote(<<byte, _rest::binary>>, _separator, state) do
    {:error,
     "unexpected character #{inspect(<<byte>>)} after closing quote at line #{state.line}"}
  end

  defp parse_unquoted(<<?", rest::binary>>, separator, %{field_started: false} = state) do
    do_parse(rest, separator, %{
      state
      | in_quotes: true,
        after_quote: false,
        field_started: true,
        row_started: true,
        quote_line: state.line
    })
  end

  defp parse_unquoted(<<?\r, ?\n, rest::binary>>, separator, state) do
    finish_row(rest, separator, state, state.line + 1)
  end

  defp parse_unquoted(<<?\n, rest::binary>>, separator, state) do
    finish_row(rest, separator, state, state.line + 1)
  end

  defp parse_unquoted(<<?\r, rest::binary>>, separator, state) do
    finish_row(rest, separator, state, state.line + 1)
  end

  defp parse_unquoted(<<byte, rest::binary>>, separator, state) when byte == separator do
    state = state |> end_field() |> Map.put(:row_started, true)
    do_parse(rest, separator, state)
  end

  defp parse_unquoted(<<byte, rest::binary>>, separator, state) do
    do_parse(rest, separator, append_byte(state, byte))
  end

  # ── State helpers ────────────────────────────────────────────────

  defp append_byte(state, byte) do
    %{state | field: [byte | state.field], field_started: true, row_started: true}
  end

  defp append_newline(state) do
    state = append_byte(state, ?\n)
    %{state | line: state.line + 1}
  end

  defp end_field(state) do
    field = state.field |> Enum.reverse() |> :erlang.list_to_binary()
    %{state | fields: [field | state.fields], field: [], field_started: false}
  end

  defp end_row(state) do
    if state.row_started do
      state = end_field(state)
      row = %{fields: Enum.reverse(state.fields), line: state.row_line}

      %{
        state
        | rows: [row | state.rows],
          fields: [],
          field: [],
          field_started: false,
          after_quote: false,
          row_started: false
      }
    else
      %{state | fields: [], field: [], field_started: false, after_quote: false}
    end
  end

  defp finish_row(rest, separator, state, next_line) do
    state = end_row(state)
    do_parse(rest, separator, %{state | line: next_line, row_line: next_line})
  end

  # ── Finalization ─────────────────────────────────────────────────

  defp finalize(%{in_quotes: true, quote_line: quote_line}) do
    {:error, "unterminated quoted field starting at line #{quote_line || 1}"}
  end

  defp finalize(state) do
    state = end_row(state)
    rows = Enum.reverse(state.rows)

    case rows do
      [] -> {:error, "missing header row"}
      [header | data] -> build_result(header.fields, data)
    end
  end

  defp build_result(headers, data) do
    if Enum.all?(headers, &(&1 == "")) do
      {:error, "missing header row"}
    else
      expected = length(headers)

      data
      |> Enum.with_index(2)
      |> Enum.reduce_while({:ok, []}, fn {row, row_number}, {:ok, acc} ->
        actual = length(row.fields)

        if actual == expected do
          {:cont, {:ok, [row.fields | acc]}}
        else
          {:halt,
           {:error,
            "CSV row #{row_number} (line #{row.line}) has #{actual} fields, expected #{expected}"}}
        end
      end)
      |> case do
        {:ok, rows} -> {:ok, %{headers: headers, rows: Enum.reverse(rows)}}
        {:error, _} = error -> error
      end
    end
  end
end

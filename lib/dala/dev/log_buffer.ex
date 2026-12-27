defmodule Dala.Dev.LogBuffer do
  @moduledoc """
  In-memory runtime log buffer for development and debugging.

  Installs an OTP `:logger` handler that stores recent log events in a bounded
  ETS table. Entries can be queried locally or over Erlang distribution.
  """

  @handler_id :dala_log_buffer
  @table :dala_log_buffer
  @default_limit 500

  @type entry :: %{
          index: pos_integer(),
          timestamp: DateTime.t(),
          level: atom(),
          message: String.t(),
          source: map()
        }

  @spec start(keyword()) :: :ok
  def start(opts \\ []) do
    limit = Keyword.get(opts, :limit, @default_limit)
    level = Keyword.get(opts, :level, :all)
    ensure_table(limit)
    set_limit(limit)

    case :logger.add_handler(@handler_id, __MODULE__, %{limit: limit}) do
      :ok -> :ok
      {:error, {:already_exist, @handler_id}} -> :ok
    end

    _ = :logger.set_handler_config(@handler_id, :level, level)
    :ok
  end

  @spec stop() :: :ok
  def stop do
    _ = :logger.remove_handler(@handler_id)

    case :ets.whereis(@table) do
      :undefined -> :ok
      _ -> :ets.delete(@table)
    end

    :ok
  end

  @spec clear() :: :ok
  def clear do
    case :ets.whereis(@table) do
      :undefined ->
        :ok

      _ ->
        limit = get_limit()
        :ets.delete_all_objects(@table)
        :ets.insert(@table, {:meta, 0, limit})
        :ok
    end
  end

  @spec list(keyword()) :: [entry()]
  def list(opts \\ []) do
    max = Keyword.get(opts, :limit)

    case :ets.whereis(@table) do
      :undefined ->
        []

      _ ->
        entries =
          :ets.select(@table, [{{:"$1", :"$2"}, [is_integer: :"$1"], [:"$2"]}])
          |> Enum.sort_by(& &1.index)

        if is_integer(max) and max >= 0, do: Enum.take(entries, -max), else: entries
    end
  end

  @spec get_limit() :: pos_integer()
  def get_limit do
    case :ets.whereis(@table) do
      :undefined ->
        @default_limit

      _ ->
        case :ets.lookup(@table, :meta) do
          [{:meta, _next, limit}] when is_integer(limit) -> limit
          _ -> @default_limit
        end
    end
  end

  @spec set_limit(pos_integer()) :: :ok
  def set_limit(limit) when is_integer(limit) and limit > 0 do
    case :ets.whereis(@table) do
      :undefined ->
        :ok

      _ ->
        case :ets.lookup(@table, :meta) do
          [{:meta, next, _}] -> :ets.insert(@table, {:meta, next, limit})
          _ -> :ets.insert(@table, {:meta, 0, limit})
        end

        :ok
    end
  end

  @spec set_level(atom()) :: :ok | {:error, term()}
  def set_level(level) when is_atom(level) do
    case :logger.set_handler_config(@handler_id, :level, level) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  @spec level() :: atom()
  def level do
    case :logger.get_handler_config(@handler_id) do
      {:ok, %{level: level}} -> level
      _ -> :all
    end
  end

  # OTP logger handler callback
  @doc false
  @spec log(map(), map()) :: :ok
  def log(%{level: level, msg: msg, meta: meta}, _config) do
    case :ets.whereis(@table) do
      :undefined ->
        :ok

      _ ->
        entry = %{
          index: next_index(),
          timestamp: timestamp(meta),
          level: level,
          message: format_msg(msg, meta),
          source: source(meta)
        }

        :ets.insert(@table, {entry.index, entry})
        trim(get_limit())
        :ok
    end
  rescue
    _ -> :ok
  end

  @doc false
  @spec log(term(), term()) :: :ok
  def log(_event, _config), do: :ok

  defp ensure_table(limit) do
    case :ets.whereis(@table) do
      :undefined ->
        :ets.new(@table, [
          :named_table,
          :set,
          :public,
          read_concurrency: true,
          write_concurrency: true
        ])

        :ets.insert(@table, {:meta, 0, limit})

      _ ->
        :ok
    end
  end

  defp next_index do
    :ets.update_counter(@table, :meta, {2, 1}, {:meta, 0, @default_limit})
  end

  defp trim(limit) do
    limit = if is_integer(limit) and limit > 0, do: limit, else: @default_limit
    size = :ets.select_count(@table, [{{:"$1", :_}, [is_integer: :"$1"], [true]}])

    if size > limit do
      drop = size - limit

      :ets.select(@table, [{{:"$1", :_}, [is_integer: :"$1"], [:"$1"]}])
      |> Enum.sort()
      |> Enum.take(drop)
      |> Enum.each(&:ets.delete(@table, &1))
    end

    :ok
  rescue
    _ -> :ok
  end

  defp format_msg({:string, msg}, _meta), do: IO.iodata_to_binary(msg)
  defp format_msg({:report, report}, _meta), do: inspect(report)

  defp format_msg({:format, fmt, args}, _meta),
    do: :io_lib.format(fmt, args) |> IO.iodata_to_binary()

  defp format_msg(msg, _meta), do: inspect(msg)

  defp timestamp(%{time: time}) when is_integer(time) do
    case DateTime.from_unix(time, :microsecond) do
      {:ok, dt} -> dt
      _ -> DateTime.utc_now()
    end
  rescue
    _ -> DateTime.utc_now()
  end

  defp timestamp(_), do: DateTime.utc_now()

  defp source(meta) do
    %{}
    |> maybe_put(:module, meta[:mfa] |> mfa_module() || meta[:module])
    |> maybe_put(:function, meta[:mfa] |> mfa_function())
    |> maybe_put(:pid, pid_to_string_safe(meta[:pid]))
    |> maybe_put(:screen, meta[:screen])
    |> maybe_put(:application, meta[:application])
  end

  defp mfa_module({m, _f, _a}), do: m
  defp mfa_module(_), do: nil
  defp mfa_function({_m, f, _a}), do: f
  defp mfa_function(_), do: nil

  defp pid_to_string_safe(pid) when is_pid(pid), do: inspect(pid)
  defp pid_to_string_safe(_), do: nil

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)
end

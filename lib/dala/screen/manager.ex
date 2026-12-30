defmodule Dala.Screen.Manager do
  @moduledoc """
  Central registry for tracking all active screens in the application.

  Screens auto-register when started and can be queried by id, name, or pid.
  Monitors registered screens so crashed processes are cleaned up automatically.
  """

  use GenServer

  @table :dala_screen_registry
  @id_counter :dala_screen_id_counter

  @doc "Starts the screen manager (supervision child spec)."
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    _ = opts
    GenServer.start_link(__MODULE__, :ok, name: __MODULE__)
  end

  @impl true
  def init(:ok) do
    if :ets.whereis(@table) == :undefined do
      :ets.new(@table, [:set, :public, :named_table, {:keypos, 1}])
    end

    if :ets.whereis(@id_counter) == :undefined do
      :ets.new(@id_counter, [:set, :public, :named_table, {:keypos, 1}])
    end

    :ets.insert(@id_counter, {:counter, 0})
    {:ok, %{monitors: %{}}}
  end

  @impl true
  def terminate(_reason, _state) do
    # Clean up ETS tables when the manager stops
    if :ets.whereis(@table) != :undefined, do: :ets.delete(@table)
    if :ets.whereis(@id_counter) != :undefined, do: :ets.delete(@id_counter)
    :ok
  end

  @impl true
  def handle_info({:DOWN, _ref, :process, pid, _reason}, %{monitors: monitors} = state) do
    # A monitored screen process crashed — clean up its ETS entries
    :ets.match_delete(@table, {:_, :_, pid, :_})
    monitors = Map.delete(monitors, pid)
    {:noreply, %{state | monitors: monitors}}
  end

  def handle_info(_message, state) do
    {:noreply, state}
  end

  @doc """
  Generates a unique screen ID.
  """
  @spec next_id() :: integer()
  def next_id do
    :ets.update_counter(@id_counter, :counter, {2, 1}, {2, 0})
  end

  @doc """
  Registers a screen with the registry.

  - `id`: auto-generated unique integer ID
  - `name`: optional screen name (atom or nil)
  - `pid`: screen process PID
  - `module`: screen module (e.g., `MyApp.HomeScreen`)
  """
  @spec register(integer(), atom() | nil, pid(), module()) :: :ok
  def register(id, name, pid, module) when is_integer(id) and is_pid(pid) do
    :ets.insert(@table, {id, name, pid, module})
    # Monitor the screen process so we clean up if it crashes
    GenServer.cast(__MODULE__, {:monitor, pid})
    :ok
  end

  @impl true
  def handle_cast({:monitor, pid}, %{monitors: monitors} = state) do
    if Map.has_key?(monitors, pid) do
      {:noreply, state}
    else
      ref = Process.monitor(pid)
      {:noreply, %{state | monitors: Map.put(monitors, pid, ref)}}
    end
  end

  @doc "Unregisters a screen by its PID (called when screen stops)."
  @spec unregister(pid()) :: :ok
  def unregister(pid) when is_pid(pid) do
    :ets.match_delete(@table, {:_, :_, pid, :_})

    :ok
  end

  @doc """
  Resolves a screen identifier (pid, id, or name) to a live screen pid.

  Returns `{:ok, pid}`, `{:error, :not_found}` if no screen matches, or
  `{:error, :dead_target}` for a registered screen whose process is no
  longer alive. Stale registry entries are cleaned up.
  """
  @spec resolve(pid() | atom() | integer()) ::
          {:ok, pid()} | {:error, :not_found | :dead_target}
  def resolve(identifier)

  def resolve(pid) when is_pid(pid) do
    case match_screens({:_, :_, pid, :_}) do
      [_ | _] -> check_alive(pid)
      [] -> {:error, :not_found}
    end
  end

  def resolve(id) when is_integer(id) do
    case safe_lookup(id) do
      [{^id, _, pid, _}] -> check_alive(pid)
      [] -> {:error, :not_found}
    end
  end

  def resolve(name) when is_atom(name) and not is_nil(name) do
    case match_screens({:_, name, :_, :_}) do
      [{_, ^name, pid, _} | _] -> check_alive(pid)
      [] -> {:error, :not_found}
    end
  end

  def resolve(_identifier), do: {:error, :not_found}

  @doc """
  Returns registration info for a screen pid as
  `%{id, name, pid, module}`.

  Returns `{:error, :not_found}` when the pid is not registered and
  `{:error, :dead_target}` when the registered process is no longer alive
  (cleaning up the stale entry).
  """
  @spec info(pid()) ::
          {:ok, %{id: integer(), name: atom() | nil, pid: pid(), module: module()}}
          | {:error, :not_found | :dead_target}
  def info(pid) when is_pid(pid) do
    case match_screens({:_, :_, pid, :_}) do
      [{id, name, ^pid, module} | _] ->
        if Process.alive?(pid) do
          {:ok, %{id: id, name: name, pid: pid, module: module}}
        else
          stale_delete(pid)
          {:error, :dead_target}
        end

      [] ->
        {:error, :not_found}
    end
  end

  def info(_identifier), do: {:error, :not_found}

  @doc """
  Sends a message to a screen identified by `identifier` (id, name, or pid).

  Raw terms are delivered unchanged. `%Dala.Message{}` structs (and
  `{:dala_message, %Dala.Message{}}` envelopes) are validated and delivered
  as `{:dala_message, message}`; invalid messages return `{:error, reason}`
  without being sent.

  Returns `:ok` if sent, `{:error, :not_found}` if identifier doesn't match
  any screen, or `{:error, :dead_target}` for a registered pid that is no
  longer alive.
  """
  @spec dispatch(pid() | atom() | integer(), term()) :: :ok | {:error, term()}
  def dispatch(identifier, message) do
    with {:ok, payload} <- normalize_payload(message),
         {:ok, pid} <- resolve(identifier) do
      send(pid, payload)
      trace_payload(payload)
      :ok
    end
  end

  @doc """
  Lists all registered screens as a list of maps with `:id`, `:name`, `:pid`, `:module`.
  """
  @spec list() :: [%{id: integer(), name: atom() | nil, pid: pid(), module: module()}]
  def list do
    :ets.tab2list(@table)
    |> Enum.map(fn {id, name, pid, module} ->
      %{id: id, name: name, pid: pid, module: module}
    end)
  end

  defp trace_payload({:dala_message, %Dala.Message{} = message}) do
    Dala.Message.Trace.broadcast(message)
  end

  defp trace_payload(_payload), do: :ok

  defp normalize_payload(%Dala.Message{} = message) do
    case Dala.Message.wrap(message) do
      {:ok, envelope} -> {:ok, envelope}
      {:error, _} = error -> error
    end
  end

  defp normalize_payload({:dala_message, %Dala.Message{}} = envelope) do
    case Dala.Message.wrap(envelope) do
      {:ok, envelope} -> {:ok, envelope}
      {:error, _} = error -> error
    end
  end

  defp normalize_payload(raw), do: {:ok, raw}

  defp match_screens(pattern) do
    if table?(), do: :ets.match_object(@table, pattern), else: []
  end

  defp safe_lookup(id) do
    if table?(), do: :ets.lookup(@table, id), else: []
  end

  defp table?, do: :ets.whereis(@table) != :undefined

  defp stale_delete(pid) do
    if table?(), do: :ets.match_delete(@table, {:_, :_, pid, :_})
    :ok
  end

  defp check_alive(pid) do
    if Process.alive?(pid) do
      {:ok, pid}
    else
      stale_delete(pid)
      {:error, :dead_target}
    end
  end
end

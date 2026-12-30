defmodule Dala.Ui.NativeView.Registry do
  @moduledoc false
  # ETS-backed registry mapping {screen_pid, id, module} → component_pid.
  # Started by Dala.App. Components register themselves on mount and deregister
  # on terminate. The screen calls reconcile/2 after each render to stop
  # components that have left the tree.
  #
  # Component ids are unique per screen across modules: a second active
  # component with the same {screen_pid, id} raises on registration.

  use GenServer

  @table __MODULE__

  @doc false
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Register a component process. Raises if an active component with the same
  `{screen_pid, id}` is already registered, regardless of module.
  """
  @spec register(pid(), atom(), module(), pid()) :: :ok
  def register(screen_pid, id, module, component_pid) do
    unless table?() do
      raise ArgumentError, "Dala.Ui.NativeView.Registry is not running"
    end

    key = {screen_pid, id, module}
    entries = entries_by_id(screen_pid, id)

    for {other_key, pid} <- entries, not Process.alive?(pid) do
      delete_entry(other_key, pid)
    end

    live = Enum.filter(entries, fn {_key, pid} -> Process.alive?(pid) end)

    case live do
      [] ->
        :ets.insert(@table, {key, component_pid})
        :ets.insert(@table, {component_pid, key})
        :ok

      [{^key, ^component_pid}] ->
        :ok

      other ->
        modules = other |> Enum.map(&elem(elem(&1, 0), 2)) |> Enum.uniq()

        raise ArgumentError,
              "Dala.Ui.NativeView: duplicate id #{inspect(id)} on screen #{inspect(screen_pid)}: " <>
                "existing module(s) #{inspect(modules)}, new module #{inspect(module)}. " <>
                "Component ids must be unique per screen."
    end
  end

  @doc "Look up the component pid for a given key."
  @spec lookup(pid(), atom(), module()) :: {:ok, pid()} | {:error, :not_found | :dead_target}
  def lookup(screen_pid, id, module) do
    if table?() do
      key = {screen_pid, id, module}

      case :ets.lookup(@table, key) do
        [{^key, pid}] ->
          if Process.alive?(pid) do
            {:ok, pid}
          else
            delete_entry(key, pid)
            {:error, :dead_target}
          end

        [] ->
          {:error, :not_found}
      end
    else
      {:error, :not_found}
    end
  end

  @doc """
  Look up an active component pid by `{screen_pid, id}` across modules.

  Returns `{:ok, pid}`, `{:error, :not_found}` when no component matches (or
  the registry is not running), or `{:error, :dead_target}` when a stale
  registration was found and cleaned up.
  """
  @spec lookup_by_id(pid(), atom()) :: {:ok, pid()} | {:error, :not_found | :dead_target}
  def lookup_by_id(screen_pid, id) do
    if table?() do
      entries = entries_by_id(screen_pid, id)
      live = find_live(entries)

      case live do
        {:ok, pid} ->
          {:ok, pid}

        :dead ->
          {:error, :dead_target}

        :none ->
          {:error, :not_found}
      end
    else
      {:error, :not_found}
    end
  end

  @doc """
  Remove any dead component registrations for `{screen_pid, id}`.
  """
  @spec cleanup_dead(pid(), atom()) :: :ok
  def cleanup_dead(screen_pid, id) do
    if table?() do
      for {key, pid} <- entries_by_id(screen_pid, id), not Process.alive?(pid) do
        delete_entry(key, pid)
      end
    end

    :ok
  end

  @doc "Remove a component registration (called from NativeView.Server.terminate)."
  @spec deregister(pid(), atom(), module()) :: :ok
  def deregister(screen_pid, id, module) do
    if table?() do
      key = {screen_pid, id, module}

      case :ets.lookup(@table, key) do
        [{^key, pid}] -> delete_entry(key, pid)
        [] -> :ok
      end
    end

    :ok
  end

  @doc """
  Stop any component processes for `screen_pid` whose {id, module} key is NOT
  in `active_keys`. Called after each render to reap components that left the tree.
  Stale entries whose process already died are removed as well.
  """
  @spec reconcile(pid(), MapSet.t()) :: :ok
  def reconcile(screen_pid, active_keys) do
    if table?() do
      entries = :ets.match_object(@table, {{screen_pid, :_, :_}, :_})

      for {{^screen_pid, id, module} = key, pid} <- entries do
        alive? = Process.alive?(pid)

        unless alive? and MapSet.member?(active_keys, {id, module}) do
          delete_entry(key, pid)
          if alive?, do: Process.exit(pid, :shutdown)
        end
      end
    end

    :ok
  end

  # ── GenServer ──────────────────────────────────────────────────────────────

  @impl GenServer
  def init(_opts) do
    :ets.new(@table, [:named_table, :public, read_concurrency: true])
    {:ok, nil}
  end

  @doc false
  @spec running?() :: boolean()
  def running?, do: table?()

  defp table?, do: :ets.whereis(@table) != :undefined

  defp entries_by_id(screen_pid, id) do
    if table?() do
      :ets.match_object(@table, {{screen_pid, id, :_}, :_})
    else
      []
    end
  end

  defp find_live(entries) do
    Enum.reduce(entries, :none, fn {key, pid}, acc ->
      if Process.alive?(pid) do
        {:ok, pid}
      else
        delete_entry(key, pid)
        if acc == :none, do: :dead, else: acc
      end
    end)
  end

  defp delete_entry(key, pid) do
    :ets.delete(@table, key)

    case :ets.lookup(@table, pid) do
      [{^pid, ^key}] -> :ets.delete(@table, pid)
      _ -> :ok
    end
  end
end

defmodule Dala.Plugin.Registry do
  @moduledoc """
  Registry for plugin management and lookup.

  Plugins are identified canonically by their `module` identity (module atom
  for compiled plugins, `{:manifest, name}` for manifest-only plugins), with an
  optional `name` alias. Component, capability, status, and state indexes are
  rebuilt deterministically on registration/unregistration so duplicate or
  stale entries cannot accumulate.
  """

  use GenServer

  @table __MODULE__.Components
  @plugin_table __MODULE__.Plugins
  @name_table __MODULE__.Names
  @capability_table __MODULE__.Capabilities
  @status_table __MODULE__.Status
  @state_table __MODULE__.State

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc """
  Registers a plugin with the runtime.

  The plugin's `__plugin_info__/0` function is called when a module is given.
  Returns `:ok` or `{:error, reason}`.
  """
  @spec register(Dala.Plugin.t() | module()) :: :ok | {:error, term()}
  def register(%Dala.Plugin{} = plugin) do
    GenServer.call(__MODULE__, {:register, plugin})
  end

  def register(module) when is_atom(module) do
    GenServer.call(__MODULE__, {:register_module, module})
  end

  @doc "Looks up the plugin for a given component type."
  @spec lookup_component(String.t()) :: {:ok, Dala.Plugin.t()} | {:error, :not_found}
  def lookup_component(component_type) do
    case :ets.lookup(@table, component_type) do
      [{^component_type, plugin}] -> {:ok, plugin}
      [] -> {:error, :not_found}
    end
  end

  @doc """
  Gets the plugin info for a plugin module, name alias, or manifest identity.
  """
  @spec get_plugin(term()) :: {:ok, Dala.Plugin.t()} | {:error, :not_found}
  def get_plugin(identifier) do
    case resolve_identity(identifier) do
      {:ok, identity} ->
        case :ets.lookup(@plugin_table, identity) do
          [{^identity, plugin}] -> {:ok, plugin}
          [] -> {:error, :not_found}
        end

      :error ->
        {:error, :not_found}
    end
  end

  @doc false
  @spec resolve(term()) :: {:ok, term(), Dala.Plugin.t()} | {:error, :not_found}
  def resolve(identifier) do
    case get_plugin(identifier) do
      {:ok, plugin} ->
        {:ok, identity(plugin), plugin}

      {:error, :not_found} ->
        {:error, :not_found}
    end
  end

  @doc false
  @spec resolve_identity(term()) :: {:ok, term()} | :error
  def resolve_identity(identifier) do
    cond do
      is_struct(identifier, Dala.Plugin) ->
        {:ok, identity(identifier)}

      true ->
        case :ets.lookup(@plugin_table, identifier) do
          [{identity, _plugin}] ->
            {:ok, identity}

          [] ->
            case :ets.lookup(@name_table, identifier) do
              [{^identifier, identity}] -> {:ok, identity}
              [] -> :error
            end
        end
    end
  end

  @doc false
  @spec identity(Dala.Plugin.t()) :: term()
  def identity(%Dala.Plugin{module: module, name: name}), do: module || name

  @doc "Gets the current status of a plugin."
  @spec get_status(term()) :: Dala.Plugin.status() | nil
  def get_status(identifier) do
    with {:ok, identity} <- resolve_identity(identifier) do
      case :ets.lookup(@status_table, identity) do
        [{^identity, status}] -> status
        [] -> nil
      end
    else
      :error -> nil
    end
  end

  @doc "Sets the status of a plugin."
  @spec set_status(term(), Dala.Plugin.status()) :: :ok | {:error, :not_found}
  def set_status(identifier, status) do
    case resolve_identity(identifier) do
      {:ok, identity} ->
        :ets.insert(@status_table, {identity, status})
        :ok

      :error ->
        {:error, :not_found}
    end
  end

  @doc "Gets the runtime state of a plugin."
  @spec get_state(term()) :: term()
  def get_state(identifier) do
    with {:ok, identity} <- resolve_identity(identifier) do
      case :ets.lookup(@state_table, identity) do
        [{^identity, state}] -> state
        [] -> nil
      end
    else
      :error -> nil
    end
  end

  @doc "Sets the runtime state of a plugin."
  @spec set_state(term(), term()) :: :ok | {:error, :not_found}
  def set_state(identifier, state) do
    case resolve_identity(identifier) do
      {:ok, identity} ->
        :ets.insert(@state_table, {identity, state})
        :ok

      :error ->
        {:error, :not_found}
    end
  end

  @doc "Lists all registered plugins in deterministic identity order."
  @spec list_plugins() :: [Dala.Plugin.t()]
  def list_plugins do
    @plugin_table
    |> :ets.tab2list()
    |> Enum.sort_by(fn {identity, _plugin} -> identity_sort_key(identity) end)
    |> Enum.map(fn {_identity, plugin} -> plugin end)
  end

  @doc "Lists all registered component types."
  @spec list_components() :: [String.t()]
  def list_components do
    @table
    |> :ets.tab2list()
    |> Enum.map(fn {type, _plugin} -> type end)
    |> Enum.sort()
  end

  @doc "Checks if a component type is registered."
  @spec has_component?(String.t()) :: boolean()
  def has_component?(component_type) do
    case :ets.lookup(@table, component_type) do
      [] -> false
      _ -> true
    end
  end

  @doc "Gets all components that support a given capability."
  @spec components_with_capability(Dala.Plugin.capability()) :: [String.t()]
  def components_with_capability(capability) do
    case :ets.lookup(@capability_table, capability) do
      [{^capability, components}] -> components
      [] -> []
    end
  end

  @doc "Checks if any registered component supports a given capability."
  @spec supports_capability?(Dala.Plugin.capability()) :: boolean()
  def supports_capability?(capability) do
    case :ets.lookup(@capability_table, capability) do
      [] -> false
      _ -> true
    end
  end

  @doc "Gets all registered capabilities."
  @spec list_capabilities() :: [Dala.Plugin.capability()]
  def list_capabilities do
    @capability_table
    |> :ets.tab2list()
    |> Enum.map(fn {cap, _} -> cap end)
    |> Enum.sort()
  end

  @doc "Unregisters a plugin."
  @spec unregister(term()) :: :ok | {:error, :not_found}
  def unregister(identifier) do
    GenServer.call(__MODULE__, {:unregister, identifier})
  end

  @doc "Clears all registrations."
  @spec clear() :: :ok
  def clear do
    GenServer.call(__MODULE__, :clear)
  end

  @doc """
  Returns plugins in topological order based on their declared dependencies.

  Ordering is deterministic (sorted by canonical plugin identity). Missing
  dependencies are ignored for ordering and reported during activation; cycles
  return `{:error, {:cycle, identities}}`.
  """
  @spec resolve_dependency_order() :: [term()] | {:error, {:cycle, [term()]}}
  def resolve_dependency_order do
    plugins =
      @plugin_table
      |> :ets.tab2list()
      |> Enum.sort_by(fn {identity, _plugin} -> identity_sort_key(identity) end)

    identities = Enum.map(plugins, fn {identity, _} -> identity end)

    graph =
      Enum.reduce(plugins, %{}, fn {identity, plugin}, acc ->
        deps =
          plugin.dependencies
          |> Enum.map(fn {dep_name, _version_req} ->
            case resolve_identity(dep_name) do
              {:ok, dep_identity} -> dep_identity
              :error -> nil
            end
          end)
          |> Enum.reject(&is_nil/1)
          |> Enum.filter(&(&1 in identities))
          |> MapSet.new()

        Map.put(acc, identity, deps)
      end)

    topological_sort(identities, graph)
  end

  @doc """
  Initializes all registered plugins in dependency order.
  """
  @spec init_all() :: :ok | {:error, term()}
  def init_all do
    case resolve_dependency_order() do
      {:error, reason} ->
        {:error, reason}

      ordered ->
        Enum.reduce_while(ordered, :ok, fn identity, :ok ->
          case Dala.Plugin.Lifecycle.init(identity) do
            {:ok, _state} -> {:cont, :ok}
            {:error, reason} -> {:halt, {:error, {identity, reason}}}
          end
        end)
    end
  end

  @doc """
  Cleans up all plugins in reverse dependency order.
  """
  @spec cleanup_all() :: :ok | {:error, term()}
  def cleanup_all do
    case resolve_dependency_order() do
      {:error, reason} ->
        {:error, reason}

      ordered ->
        ordered
        |> Enum.reverse()
        |> Enum.reduce_while(:ok, fn identity, :ok ->
          case Dala.Plugin.Lifecycle.cleanup(identity) do
            :ok -> {:cont, :ok}
            {:error, reason} -> {:halt, {:error, {identity, reason}}}
          end
        end)
    end
  end

  @doc "Finds all plugins that provide a given capability."
  @spec find_by_capability(atom()) :: [Dala.Plugin.t()]
  def find_by_capability(capability) do
    list_plugins()
    |> Enum.filter(fn plugin -> capability in plugin.capabilities end)
  end

  @doc "Finds all plugins that support a given platform."
  @spec find_by_platform(Dala.Plugin.platform()) :: [Dala.Plugin.t()]
  def find_by_platform(platform) do
    list_plugins()
    |> Enum.filter(fn plugin -> platform in plugin.platforms end)
  end

  # ── GenServer ──────────────────────────────────────────────────────────────

  @impl GenServer
  def init(_opts) do
    :ets.new(@table, [:named_table, :public, read_concurrency: true])
    :ets.new(@plugin_table, [:named_table, :public, read_concurrency: true])
    :ets.new(@name_table, [:named_table, :public, read_concurrency: true])
    :ets.new(@capability_table, [:named_table, :public, read_concurrency: true])
    :ets.new(@status_table, [:named_table, :public, read_concurrency: true])
    :ets.new(@state_table, [:named_table, :public, read_concurrency: true])
    {:ok, nil}
  end

  @impl GenServer
  def handle_call({:register, plugin}, _from, state) do
    case validate_and_register(plugin) do
      :ok -> {:reply, :ok, state}
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  @impl GenServer
  def handle_call({:register_module, module}, _from, state) do
    result =
      try do
        module.__plugin_info__()
      rescue
        error -> {:error, {:invalid_plugin, Exception.message(error)}}
      catch
        kind, reason -> {:error, {:invalid_plugin, {kind, reason}}}
      end

    reply =
      case result do
        %Dala.Plugin{} = plugin ->
          validate_and_register(plugin)

        _other ->
          {:error, :invalid_plugin}
      end

    {:reply, reply, state}
  end

  @impl GenServer
  def handle_call({:unregister, identifier}, _from, state) do
    case resolve_identity(identifier) do
      {:ok, identity} ->
        :ets.delete(@plugin_table, identity)
        :ets.delete(@status_table, identity)
        :ets.delete(@state_table, identity)
        rebuild_indexes()
        {:reply, :ok, state}

      :error ->
        {:reply, {:error, :not_found}, state}
    end
  end

  @impl GenServer
  def handle_call(:clear, _from, state) do
    :ets.delete_all_objects(@table)
    :ets.delete_all_objects(@plugin_table)
    :ets.delete_all_objects(@name_table)
    :ets.delete_all_objects(@capability_table)
    :ets.delete_all_objects(@status_table)
    :ets.delete_all_objects(@state_table)
    {:reply, :ok, state}
  end

  # ── Private ────────────────────────────────────────────────────────────────

  defp validate_and_register(%Dala.Plugin{} = plugin) do
    identity = identity(plugin)

    cond do
      identity == nil ->
        {:error, :invalid_identity}

      true ->
        plugin = %{plugin | module: identity}

        with :ok <- check_name_conflict(plugin, identity),
             :ok <- check_component_conflicts(plugin, identity) do
          existing = :ets.lookup(@plugin_table, identity)

          status =
            case existing do
              [{^identity, _existing_plugin}] ->
                case :ets.lookup(@status_table, identity) do
                  [{^identity, status}] -> status
                  [] -> plugin.status || :registered
                end

              [] ->
                plugin.status || :registered
            end

          plugin_state =
            case existing do
              [{^identity, _existing_plugin}] ->
                case :ets.lookup(@state_table, identity) do
                  [{^identity, stored_state}] -> stored_state
                  [] -> plugin.state
                end

              [] ->
                plugin.state
            end

          :ets.insert(@plugin_table, {identity, plugin})
          :ets.insert(@status_table, {identity, status})
          :ets.insert(@state_table, {identity, plugin_state})
          rebuild_indexes()
          :ok
        end
    end
  end

  defp check_name_conflict(plugin, identity) do
    name = plugin.name

    if is_nil(name) do
      :ok
    else
      plugin_conflict =
        case :ets.lookup(@plugin_table, name) do
          [{other_identity, _plugin}] when other_identity != identity ->
            {:error, {:name_conflict, name, other_identity}}

          _ ->
            :ok
        end

      name_conflict =
        case :ets.lookup(@name_table, name) do
          [{^name, other_identity}] when other_identity != identity ->
            {:error, {:name_conflict, name, other_identity}}

          _ ->
            :ok
        end

      if plugin_conflict != :ok, do: plugin_conflict, else: name_conflict
    end
  end

  defp check_component_conflicts(plugin, identity) do
    Enum.reduce_while(plugin.components, :ok, fn {type, _component}, :ok ->
      case :ets.lookup(@table, type) do
        [{^type, existing_plugin}] ->
          if identity(existing_plugin) == identity do
            {:cont, :ok}
          else
            {:halt, {:error, {:component_conflict, type, identity(existing_plugin)}}}
          end

        [] ->
          {:cont, :ok}
      end
    end)
  end

  defp rebuild_indexes do
    :ets.delete_all_objects(@table)
    :ets.delete_all_objects(@capability_table)
    :ets.delete_all_objects(@name_table)

    entries = :ets.tab2list(@plugin_table)

    Enum.each(entries, fn {identity, plugin} ->
      if plugin.name do
        :ets.insert(@name_table, {plugin.name, identity})
      end

      Enum.each(plugin.components, fn {type, _component} ->
        :ets.insert(@table, {type, plugin})
      end)
    end)

    capability_components =
      Enum.reduce(entries, %{}, fn {_identity, plugin}, acc ->
        Enum.reduce(plugin.components, acc, fn {_type, component}, inner_acc ->
          Enum.reduce(component.capabilities, inner_acc, fn capability, cap_acc ->
            Map.update(cap_acc, capability, MapSet.new([component.name]), fn set ->
              MapSet.put(set, component.name)
            end)
          end)
        end)
      end)

    Enum.each(capability_components, fn {capability, components} ->
      :ets.insert(@capability_table, {capability, components |> MapSet.to_list() |> Enum.sort()})
    end)
  end

  defp topological_sort(nodes, graph) do
    remaining = MapSet.new(nodes)
    do_topological_sort(remaining, graph, [])
  end

  defp do_topological_sort(remaining, _graph, result) when remaining == %MapSet{} do
    Enum.reverse(result)
  end

  defp do_topological_sort(remaining, graph, result) do
    sorted_remaining =
      remaining
      |> MapSet.to_list()
      |> Enum.sort_by(&identity_sort_key/1)

    ready =
      Enum.find(sorted_remaining, fn node ->
        deps = Map.get(graph, node, MapSet.new())

        deps
        |> Enum.filter(&MapSet.member?(remaining, &1))
        |> Enum.empty?()
      end)

    case ready do
      nil ->
        {:error, {:cycle, sorted_remaining}}

      node ->
        do_topological_sort(MapSet.delete(remaining, node), graph, [node | result])
    end
  end

  defp identity_sort_key(identity) when is_atom(identity), do: {0, Atom.to_string(identity)}
  defp identity_sort_key(identity) when is_binary(identity), do: {1, identity}
  defp identity_sort_key(identity), do: {2, inspect(identity)}
end

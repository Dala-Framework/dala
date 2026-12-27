defmodule Dala.Plugin.Lifecycle do
  @moduledoc """
  Lifecycle management for Dala plugins.

  Manages the state transitions of plugins through their lifecycle:

      :registered → :initialized → :active → :registered → :unloaded

  Lifecycle functions accept a plugin module, name alias, or manifest
  identity. Unregistered plugins return `{:error, :not_registered}`.
  """

  alias Dala.Plugin.Registry

  @type status :: :registered | :initialized | :active | :error | :unloaded

  @doc """
  Initializes a plugin by calling its `init/1` callback.

  Transitions status from `:registered` → `:initialized` on success.
  Transitions to `:error` on failure.
  """
  @spec init(module() | term(), keyword()) :: {:ok, term()} | {:error, term()}
  def init(plugin_identifier, opts \\ []) do
    with {:ok, identity, plugin} <- resolve(plugin_identifier) do
      current_status = Registry.get_status(identity)

      if current_status != :registered do
        {:error, {:invalid_transition, current_status, :initialized}}
      else
        case invoke(plugin, :init, [opts], {:ok, nil}) do
          {:ok, state} ->
            Registry.set_status(identity, :initialized)
            Registry.set_state(identity, state)
            {:ok, state}

          {:error, reason} ->
            Registry.set_status(identity, :error)
            {:error, reason}

          other ->
            Registry.set_status(identity, :error)
            {:error, {:invalid_callback_return, other}}
        end
      end
    end
  end

  @doc """
  Activates a plugin, transitioning from `:initialized` → `:active`.

  Checks that all declared dependencies are satisfied (registered and
  version-compatible) before allowing activation.
  """
  @spec activate(term()) :: :ok | {:error, term()}
  def activate(plugin_identifier) do
    with {:ok, identity, _plugin} <- resolve(plugin_identifier) do
      current_status = Registry.get_status(identity)

      if current_status != :initialized do
        {:error, {:invalid_transition, current_status, :active}}
      else
        case check_dependencies(identity) do
          :ok ->
            Registry.set_status(identity, :active)
            :ok

          {:error, reason} ->
            {:error, reason}
        end
      end
    end
  end

  @doc """
  Deactivates a plugin, transitioning from `:active` → `:registered`.
  """
  @spec deactivate(term()) :: :ok | {:error, term()}
  def deactivate(plugin_identifier) do
    with {:ok, identity, _plugin} <- resolve(plugin_identifier) do
      current_status = Registry.get_status(identity)

      if current_status != :active do
        {:error, {:invalid_transition, current_status, :registered}}
      else
        Registry.set_status(identity, :registered)
        :ok
      end
    end
  end

  @doc """
  Cleans up a plugin by calling its `cleanup/1` callback with its current
  runtime state.

  Transitions to `:unloaded` and clears state on success; marks `:error` when
  the callback fails.
  """
  @spec cleanup(term()) :: :ok | {:error, term()}
  def cleanup(plugin_identifier) do
    with {:ok, identity, plugin} <- resolve(plugin_identifier) do
      current_status = Registry.get_status(identity)

      if current_status in [:registered, :initialized, :active, :error] do
        state = Registry.get_state(identity)

        case invoke(plugin, :cleanup, [state], :ok) do
          :ok ->
            Registry.set_status(identity, :unloaded)
            Registry.set_state(identity, nil)
            :ok

          {:error, reason} ->
            Registry.set_status(identity, :error)
            {:error, reason}

          other ->
            Registry.set_status(identity, :error)
            {:error, {:invalid_callback_return, other}}
        end
      else
        {:error, {:invalid_transition, current_status, :unloaded}}
      end
    end
  end

  @doc """
  Validates that all declared dependencies are registered and version-compatible.
  """
  @spec check_dependencies(term()) :: :ok | {:error, term()}
  def check_dependencies(plugin_identifier) do
    with {:ok, _identity, plugin} <- resolve(plugin_identifier) do
      do_check_dependencies(plugin.dependencies)
    end
  end

  defp do_check_dependencies(dependencies) do
    unsatisfied =
      Enum.filter(dependencies, fn {dep_name, version_req} ->
        case Registry.get_plugin(dep_name) do
          {:ok, dep_plugin} ->
            not version_satisfied?(dep_plugin.schema_version, version_req)

          {:error, :not_found} ->
            true
        end
      end)

    if unsatisfied == [] do
      :ok
    else
      reasons =
        Enum.map(unsatisfied, fn {dep_name, version_req} ->
          case Registry.get_plugin(dep_name) do
            {:ok, dep_plugin} ->
              {dep_name, {:version_mismatch, dep_plugin.schema_version, version_req}}

            {:error, :not_found} ->
              {dep_name, {:not_registered, version_req}}
          end
        end)

      {:error, {:unsatisfied, reasons}}
    end
  end

  @doc """
  Negotiates capabilities between what a consumer requires and what a plugin provides.
  """
  @spec negotiate_capabilities(term(), [atom()]) ::
          {:ok, [atom()]} | {:error, term()}
  def negotiate_capabilities(plugin_identifier, required_caps) do
    with {:ok, _identity, plugin} <- resolve(plugin_identifier) do
      do_negotiate_capabilities(plugin.capabilities, required_caps)
    end
  end

  defp do_negotiate_capabilities(provided, required_caps) do
    available = Enum.filter(required_caps, &(&1 in provided))
    missing = Enum.filter(required_caps, &(&1 not in provided))

    if missing == [] do
      {:ok, available}
    else
      {:error, {:missing, missing}}
    end
  end

  @doc """
  Checks whether a plugin supports a given platform.

  Returns `false` for unregistered plugins instead of raising.
  """
  @spec supports_platform?(term(), Dala.Plugin.platform()) :: boolean()
  def supports_platform?(plugin_identifier, platform) do
    case resolve(plugin_identifier) do
      {:ok, _identity, plugin} -> platform in plugin.platforms
      {:error, _reason} -> false
    end
  end

  @doc """
  Returns the current lifecycle status of a plugin, or `:not_registered`.
  """
  @spec status(term()) :: status() | :not_registered
  def status(plugin_identifier) do
    case resolve(plugin_identifier) do
      {:ok, identity, _plugin} ->
        Registry.get_status(identity) || :not_registered

      {:error, _reason} ->
        :not_registered
    end
  end

  # ── Private ────────────────────────────────────────────────────────────────

  defp resolve(plugin_identifier) do
    case Registry.resolve(plugin_identifier) do
      {:ok, identity, plugin} -> {:ok, identity, plugin}
      {:error, :not_found} -> {:error, :not_registered}
    end
  end

  defp invoke(plugin, function, args, default) do
    module = plugin.module

    if is_atom(module) and not is_nil(module) and
         callback_exported?(module, function, length(args)) do
      apply(module, function, args)
    else
      default
    end
  end

  defp callback_exported?(module, function, arity) do
    try do
      Code.ensure_loaded?(module) and function_exported?(module, function, arity)
    rescue
      _ -> false
    catch
      _, _ -> false
    end
  end

  # Version satisfaction check supporting Version requirements and exact matches.
  defp version_satisfied?(actual_version, version_req) do
    case Version.parse(actual_version) do
      {:ok, parsed} ->
        try do
          case Version.parse_requirement(version_req) do
            {:ok, req} -> Version.match?(parsed, req)
            :error -> actual_version == version_req
          end
        rescue
          _ -> actual_version == version_req
        end

      :error ->
        actual_version == version_req
    end
  end
end

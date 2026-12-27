defmodule Dala.Plugin.Manifest do
  @moduledoc """
  Generates and validates native plugin manifests for iOS and Android.

  Manifests describe available plugin components, native mappings,
  capabilities, permissions, dependencies, and protocol compatibility. Decoding
  and registration validate manifest content before touching the registry and
  never create atoms from untrusted manifest strings.
  """

  alias Dala.Plugin
  alias Dala.Plugin.Protocol
  alias Dala.Plugin.Registry

  @platform_map %{"ios" => :ios, "android" => :android, "web" => :web}

  @capability_map %{
    "gestures" => :gestures,
    "accessibility" => :accessibility,
    "animation" => :animation,
    "textures" => :textures,
    "overlay" => :overlay,
    "clipping" => :clipping,
    "touch" => :touch,
    "keyboard" => :keyboard,
    "focus" => :focus
  }

  @permission_map %{
    "camera" => :camera,
    "microphone" => :microphone,
    "photo_library" => :photo_library,
    "location" => :location,
    "notifications" => :notifications,
    "bluetooth" => :bluetooth,
    "wifi" => :wifi,
    "storage" => :storage
  }

  @status_map %{
    "registered" => :registered,
    "initialized" => :initialized,
    "active" => :active,
    "error" => :error,
    "unloaded" => :unloaded
  }

  @doc """
  Generates a manifest for the given plugin.

  The manifest is a JSON-compatible map describing all components, native
  mappings, supported capabilities, and metadata.
  """
  @spec generate(Plugin.t()) :: map()
  def generate(plugin) do
    components =
      Enum.map(plugin.components, fn {_name, component} ->
        {component.name, component.natives}
      end)
      |> Map.new()

    capabilities =
      Enum.map(plugin.components, fn {name, component} ->
        {name, component.capabilities}
      end)
      |> Map.new()

    dependencies =
      Enum.map(plugin.dependencies, fn {name, version_req} ->
        %{"name" => to_string(name), "version" => version_req}
      end)

    native_modules =
      Enum.reduce(Map.to_list(plugin.native_modules), %{}, fn {platform, modules}, acc ->
        Map.put(acc, to_string(platform), Enum.map(modules, &to_string/1))
      end)

    plugin_version = if plugin.plugin_version, do: plugin.plugin_version, else: "0.0.0"

    events =
      Enum.map(plugin.events, fn {name, mod} ->
        %{
          "name" => Atom.to_string(name),
          "module" => to_string(mod)
        }
      end)

    %{
      "schema_version" => plugin.schema_version,
      "protocol_version" => plugin.protocol_version,
      "runtime_protocol_version" => Protocol.current_version(),
      "native_api_version" => plugin.native_api_version,
      "description" => plugin.description,
      "permissions" => Enum.map(plugin.permissions, &to_string/1),
      "dependencies" => dependencies,
      "platforms" => Enum.map(plugin.platforms, &to_string/1),
      "capabilities" => Enum.map(plugin.capabilities, &to_string/1),
      "native_modules" => native_modules,
      "status" => to_string(plugin.status),
      "components" => components,
      "capabilities_by_component" => capabilities,
      "plugin_version" => plugin_version,
      "events" => events,
      "dala_requires" => plugin.dala_requires,
      "metadata" => %{
        "plugin" => to_string(plugin.name),
        "generated_at" => DateTime.utc_now() |> DateTime.to_iso8601()
      }
    }
  end

  @doc "Encodes the manifest as JSON."
  @spec to_json(Plugin.t()) :: String.t()
  def to_json(plugin) do
    generate(plugin)
    |> Jason.encode!()
  end

  @doc "Writes the manifest to a file, creating parent directories if needed."
  @spec write_to_file(Plugin.t(), String.t()) :: :ok | {:error, term()}
  def write_to_file(plugin, path) do
    json = to_json(plugin)

    with :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(path, json) do
      :ok
    end
  end

  @doc """
  Decodes and validates a manifest from JSON.

  Returns `{:ok, manifest}` or `{:error, reason}`.
  """
  @spec from_json(String.t()) :: {:ok, map()} | {:error, term()}
  def from_json(json) do
    with {:ok, data} <- Jason.decode(json),
         :ok <- validate(data) do
      {:ok, data}
    end
  end

  @doc """
  Validates a manifest map's structure, versions, platforms, capabilities,
  permissions, dependencies, and component shapes.

  Returns `:ok` or `{:error, reason}` without changing the registry.
  """
  @spec validate(term()) :: :ok | {:error, term()}
  def validate(manifest) when is_map(manifest) do
    with :ok <- validate_versions(manifest),
         :ok <- validate_description(manifest),
         :ok <- validate_permissions(manifest),
         :ok <- validate_platforms(manifest),
         :ok <- validate_capabilities(manifest),
         :ok <- validate_capabilities_by_component(manifest),
         :ok <- validate_dependencies(manifest),
         :ok <- validate_components(manifest),
         :ok <- validate_native_modules(manifest),
         :ok <- validate_events(manifest),
         :ok <- validate_status(manifest) do
      :ok
    end
  end

  def validate(_other), do: {:error, :invalid_manifest}

  @doc """
  Registers one plugin from a validated manifest with the runtime.

  Returns `:ok` or `{:error, reason}`. Invalid manifests leave the registry
  unchanged and never create atoms from manifest strings.
  """
  @spec register_from_manifest(map()) :: :ok | {:error, term()}
  def register_from_manifest(manifest) do
    with :ok <- validate(manifest) do
      plugin = build_plugin(manifest)
      Registry.register(plugin)
    end
  end

  # ── Validation ─────────────────────────────────────────────────────────────

  defp validate_versions(manifest) do
    with :ok <- validate_semver(Map.get(manifest, "schema_version"), "schema_version"),
         :ok <- validate_semver(Map.get(manifest, "native_api_version"), "native_api_version"),
         :ok <- validate_protocol_version(Map.get(manifest, "protocol_version")) do
      :ok
    end
  end

  defp validate_semver(version, field) when is_binary(version) do
    case Version.parse(version) do
      {:ok, _parsed} -> :ok
      :error -> {:error, {:invalid_version, field, version}}
    end
  end

  defp validate_semver(other, field), do: {:error, {:invalid_version, field, other}}

  defp validate_protocol_version(version) do
    if Protocol.compatible?(version) do
      :ok
    else
      {:error, {:unsupported_protocol_version, version, Protocol.current_version()}}
    end
  end

  defp validate_description(manifest) do
    case Map.get(manifest, "description") do
      nil -> :ok
      value when is_binary(value) -> :ok
      other -> {:error, {:invalid_description, other}}
    end
  end

  defp validate_permissions(manifest) do
    case Map.get(manifest, "permissions", []) do
      permissions when is_list(permissions) ->
        Enum.reduce_while(permissions, :ok, fn permission, :ok ->
          case normalize_permission(permission) do
            {:ok, _} -> {:cont, :ok}
            {:error, reason} -> {:halt, {:error, reason}}
          end
        end)

      other ->
        {:error, {:invalid_permissions, other}}
    end
  end

  defp validate_platforms(manifest) do
    case Map.get(manifest, "platforms", []) do
      platforms when is_list(platforms) ->
        Enum.reduce_while(platforms, :ok, fn platform, :ok ->
          case normalize_platform(platform) do
            {:ok, _} -> {:cont, :ok}
            {:error, reason} -> {:halt, {:error, reason}}
          end
        end)

      other ->
        {:error, {:invalid_platforms, other}}
    end
  end

  defp validate_capabilities(manifest) do
    case Map.get(manifest, "capabilities", []) do
      capabilities when is_list(capabilities) ->
        validate_capability_list(capabilities, "capabilities")

      capabilities when is_map(capabilities) ->
        Enum.reduce_while(capabilities, :ok, fn {_component, caps}, :ok ->
          if is_list(caps) do
            case validate_capability_list(caps, "capabilities") do
              :ok -> {:cont, :ok}
              error -> {:halt, error}
            end
          else
            {:halt, {:error, {:invalid_capabilities, caps}}}
          end
        end)

      other ->
        {:error, {:invalid_capabilities, other}}
    end
  end

  defp validate_capability_list(capabilities, field) do
    Enum.reduce_while(capabilities, :ok, fn capability, :ok ->
      case normalize_capability(capability) do
        {:ok, _} -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, {:invalid_capability, field, reason}}}
      end
    end)
  end

  defp validate_capabilities_by_component(manifest) do
    case Map.get(manifest, "capabilities_by_component", %{}) do
      capabilities when is_map(capabilities) ->
        Enum.reduce_while(capabilities, :ok, fn {component_name, caps}, :ok ->
          cond do
            not is_binary(component_name) ->
              {:halt, {:error, {:invalid_capabilities_component, component_name}}}

            not is_list(caps) ->
              {:halt, {:error, {:invalid_capabilities, caps}}}

            true ->
              case validate_capability_list(caps, "capabilities_by_component") do
                :ok -> {:cont, :ok}
                error -> {:halt, error}
              end
          end
        end)

      other ->
        {:error, {:invalid_capabilities_by_component, other}}
    end
  end

  defp validate_dependencies(manifest) do
    case Map.get(manifest, "dependencies", []) do
      dependencies when is_list(dependencies) ->
        Enum.reduce_while(dependencies, :ok, fn dependency, :ok ->
          case validate_dependency(dependency) do
            :ok -> {:cont, :ok}
            error -> {:halt, error}
          end
        end)

      other ->
        {:error, {:invalid_dependencies, other}}
    end
  end

  defp validate_dependency(%{"name" => name, "version" => version})
       when is_binary(name) and is_binary(version) do
    requirement_ok? =
      case Version.parse_requirement(version) do
        {:ok, _} -> true
        :error -> match?({:ok, _}, Version.parse(version))
      end

    if requirement_ok? do
      :ok
    else
      {:error, {:invalid_dependency_version, name, version}}
    end
  end

  defp validate_dependency(other), do: {:error, {:invalid_dependency, other}}

  defp validate_components(manifest) do
    case Map.get(manifest, "components") do
      components when is_map(components) and map_size(components) > 0 ->
        Enum.reduce_while(components, :ok, fn {name, natives}, :ok ->
          with true <- is_binary(name) and name != "",
               :ok <- validate_native_mappings(natives) do
            {:cont, :ok}
          else
            {:error, reason} -> {:halt, {:error, reason}}
            false -> {:halt, {:error, {:invalid_component_name, name}}}
          end
        end)

      components when is_map(components) ->
        {:error, {:invalid_components, :empty}}

      other ->
        {:error, {:invalid_components, other}}
    end
  end

  defp validate_native_mappings(natives) when is_map(natives) do
    Enum.reduce_while(natives, :ok, fn {platform, class_name}, :ok ->
      cond do
        not is_binary(platform) ->
          {:halt, {:error, {:invalid_native_platform, platform}}}

        not is_binary(class_name) or class_name == "" ->
          {:halt, {:error, {:invalid_native_class, platform, class_name}}}

        not Map.has_key?(@platform_map, platform) ->
          {:halt, {:error, {:unknown_platform, platform}}}

        true ->
          {:cont, :ok}
      end
    end)
  end

  defp validate_native_mappings(other), do: {:error, {:invalid_native_mappings, other}}

  defp validate_native_modules(manifest) do
    case Map.get(manifest, "native_modules", %{}) do
      modules when is_map(modules) ->
        Enum.reduce_while(modules, :ok, fn {platform, mods}, :ok ->
          cond do
            not Map.has_key?(@platform_map, platform) ->
              {:halt, {:error, {:unknown_platform, platform}}}

            not is_list(mods) or not Enum.all?(mods, &is_binary/1) ->
              {:halt, {:error, {:invalid_native_modules, platform, mods}}}

            true ->
              {:cont, :ok}
          end
        end)

      other ->
        {:error, {:invalid_native_modules, other}}
    end
  end

  defp validate_events(manifest) do
    case Map.get(manifest, "events", []) do
      events when is_list(events) ->
        Enum.reduce_while(events, :ok, fn event, :ok ->
          if is_map(event) do
            if is_binary(Map.get(event, "name")) and is_binary(Map.get(event, "module")) do
              {:cont, :ok}
            else
              {:halt, {:error, {:invalid_event, event}}}
            end
          else
            {:halt, {:error, {:invalid_event, event}}}
          end
        end)

      other ->
        {:error, {:invalid_events, other}}
    end
  end

  defp validate_status(manifest) do
    case Map.get(manifest, "status", "registered") do
      status when is_binary(status) ->
        if Map.has_key?(@status_map, status), do: :ok, else: {:error, {:invalid_status, status}}

      status when is_atom(status) ->
        if status in Map.values(@status_map), do: :ok, else: {:error, {:invalid_status, status}}

      other ->
        {:error, {:invalid_status, other}}
    end
  end

  # ── Building a plugin from a validated manifest ────────────────────────────

  defp build_plugin(manifest) do
    components = Map.get(manifest, "components", %{})
    plugin_name = manifest_plugin_name(manifest, components)
    identity = {:manifest, plugin_name}

    component_capabilities = component_capabilities(manifest)

    built_components =
      Enum.map(components, fn {component_name, native_mappings} ->
        capabilities =
          Map.get(component_capabilities, component_name, [])
          |> Enum.map(fn value ->
            {:ok, atom} = normalize_capability(value)
            atom
          end)
          |> Enum.uniq()

        component = %Dala.Plugin.Component{
          name: component_name,
          plugin: identity,
          natives: normalize_native_map(native_mappings),
          capabilities: capabilities
        }

        {component_name, component}
      end)
      |> Map.new()

    global_capabilities =
      case Map.get(manifest, "capabilities", []) do
        capabilities when is_list(capabilities) ->
          capabilities
          |> Enum.map(fn value ->
            {:ok, atom} = normalize_capability(value)
            atom
          end)
          |> Enum.uniq()

        capabilities when is_map(capabilities) ->
          capabilities
          |> Map.values()
          |> List.flatten()
          |> Enum.map(fn value ->
            {:ok, atom} = normalize_capability(value)
            atom
          end)
          |> Enum.uniq()

        _ ->
          []
      end

    all_capabilities =
      (global_capabilities ++
         Enum.flat_map(built_components, fn {_name, comp} -> comp.capabilities end))
      |> Enum.uniq()

    permissions =
      Map.get(manifest, "permissions", [])
      |> Enum.map(fn permission -> elem(normalize_permission(permission), 1) end)

    platforms =
      Map.get(manifest, "platforms", [])
      |> Enum.map(fn platform -> elem(normalize_platform(platform), 1) end)

    dependencies =
      Map.get(manifest, "dependencies", [])
      |> Enum.map(fn %{"name" => name, "version" => version} -> {name, version} end)

    native_modules =
      Map.get(manifest, "native_modules", %{})
      |> Enum.reduce(%{}, fn {platform, mods}, acc ->
        Map.put(acc, elem(normalize_platform(platform), 1), mods)
      end)

    %Plugin{
      module: identity,
      name: plugin_name,
      description: Map.get(manifest, "description"),
      schema_version: Map.get(manifest, "schema_version"),
      plugin_version: Map.get(manifest, "plugin_version", "0.0.0"),
      protocol_version: Map.get(manifest, "protocol_version"),
      native_api_version: Map.get(manifest, "native_api_version"),
      components: built_components,
      permissions: permissions,
      dependencies: dependencies,
      platforms: platforms,
      capabilities: all_capabilities,
      events: %{},
      dala_requires: Map.get(manifest, "dala_requires"),
      status: normalize_status(Map.get(manifest, "status", "registered")),
      native_modules: native_modules,
      metadata: Map.get(manifest, "metadata", %{})
    }
  end

  defp manifest_plugin_name(manifest, components) do
    metadata = Map.get(manifest, "metadata", %{})

    case Map.get(metadata, "plugin") do
      name when is_binary(name) and name != "" ->
        name

      _ ->
        components
        |> Map.keys()
        |> Enum.sort()
        |> Enum.join(",")
        |> case do
          "" -> "manifest"
          name -> name
        end
    end
  end

  defp component_capabilities(manifest) do
    by_component = Map.get(manifest, "capabilities_by_component", %{})

    legacy =
      case Map.get(manifest, "capabilities", %{}) do
        map when is_map(map) -> map
        _ -> %{}
      end

    Map.merge(legacy, if(is_map(by_component), do: by_component, else: %{}))
  end

  defp normalize_native_map(natives) do
    Enum.reduce(natives, %{}, fn {platform, class_name}, acc ->
      Map.put(acc, to_string(platform), class_name)
    end)
  end

  defp normalize_permission(permission) when is_binary(permission) do
    case Map.fetch(@permission_map, permission) do
      {:ok, atom} -> {:ok, atom}
      :error -> {:error, {:unknown_permission, permission}}
    end
  end

  defp normalize_permission(permission) when is_atom(permission) do
    if permission in Map.values(@permission_map),
      do: {:ok, permission},
      else: {:error, {:unknown_permission, permission}}
  end

  defp normalize_permission(other), do: {:error, {:unknown_permission, other}}

  defp normalize_capability(capability) when is_binary(capability) do
    case Map.fetch(@capability_map, capability) do
      {:ok, atom} -> {:ok, atom}
      :error -> {:error, {:unknown_capability, capability}}
    end
  end

  defp normalize_capability(capability) when is_atom(capability) do
    if capability in Map.values(@capability_map),
      do: {:ok, capability},
      else: {:error, {:unknown_capability, capability}}
  end

  defp normalize_capability(other), do: {:error, {:unknown_capability, other}}

  defp normalize_platform(platform) when is_binary(platform) do
    case Map.fetch(@platform_map, platform) do
      {:ok, atom} -> {:ok, atom}
      :error -> {:error, {:unknown_platform, platform}}
    end
  end

  defp normalize_platform(platform) when is_atom(platform) do
    if platform in Map.values(@platform_map),
      do: {:ok, platform},
      else: {:error, {:unknown_platform, platform}}
  end

  defp normalize_platform(other), do: {:error, {:unknown_platform, other}}

  defp normalize_status(status) when is_binary(status),
    do: Map.get(@status_map, status, :registered)

  defp normalize_status(status) when is_atom(status), do: status
  defp normalize_status(_), do: :registered
end

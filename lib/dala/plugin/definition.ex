defmodule Dala.Plugin.Definition do
  @moduledoc false

  # Pure normalization/assembly helpers for plugin compile-time metadata.
  # Used by Dala.Plugin.__before_compile__/1 to keep macro code small and testable.

  @type attrs :: %{
          required(:name) => atom() | nil,
          required(:module) => module(),
          required(:version) => String.t() | nil,
          required(:dala_requires) => String.t() | nil,
          required(:schema_version) => String.t(),
          required(:protocol_version) => integer(),
          required(:native_api_version) => String.t(),
          required(:description) => String.t() | nil,
          required(:components) => [Dala.Plugin.Component.t()],
          required(:permissions) => [atom()],
          required(:dependencies) => [{atom(), String.t()}],
          required(:platforms) => [atom()],
          required(:capabilities_from_opts) => [atom()],
          required(:native_modules) => [{atom(), module()}],
          required(:events) => map(),
          required(:metadata) => map()
        }

  @spec normalize_name(atom() | nil, module()) :: atom() | module()
  def normalize_name(nil, module), do: module
  def normalize_name(name, _module), do: name

  @spec normalize_native_modules(boolean(), list(), list()) :: %{optional(atom()) => [module()]}
  def normalize_native_modules(true, block_natives, _decls) do
    Enum.reduce(block_natives || [], %{}, fn {platform, module}, acc ->
      Map.update(acc, platform, [module], fn existing -> existing ++ [module] end)
    end)
  end

  def normalize_native_modules(_block_used, _block_natives, decls) do
    Enum.reduce(decls || [], %{}, fn {platform, module}, acc ->
      Map.update(acc, platform, [module], fn existing -> existing ++ [module] end)
    end)
  end

  @spec normalize_list(boolean(), list() | nil, list() | nil, keyword()) :: list()
  def normalize_list(block_used, block_items, top_items, opts \\ [])

  def normalize_list(true, block_items, _top_items, _opts), do: Enum.reverse(block_items || [])

  def normalize_list(_block_used, _block_items, top_items, opts) do
    items = Enum.reverse(top_items || [])

    case Keyword.get(opts, :merge) do
      nil -> items
      extra -> Enum.uniq(items ++ (extra || []))
    end
  end

  @spec normalize_components([Dala.Plugin.Component.t()] | nil) :: %{
          String.t() => Dala.Plugin.Component.t()
        }
  def normalize_components(nil), do: %{}

  def normalize_components(comps) do
    duplicates =
      comps
      |> Enum.map(& &1.name)
      |> Enum.frequencies()
      |> Enum.filter(fn {_name, count} -> count > 1 end)
      |> Enum.map(&elem(&1, 0))
      |> Enum.sort()

    if duplicates != [] do
      plugin = comps |> List.first() |> Map.get(:plugin)

      raise ArgumentError,
            "duplicate component declaration(s) in #{inspect(plugin)}: #{Enum.join(duplicates, ", ")}"
    end

    Enum.into(Enum.reverse(comps), %{}, &{&1.name, &1})
  end

  @spec normalize_capabilities(map(), [atom()]) :: [atom()]
  def normalize_capabilities(components_map, capabilities_from_opts) do
    components_map
    |> Enum.flat_map(fn {_name, comp} -> comp.capabilities end)
    |> Enum.concat(capabilities_from_opts || [])
    |> Enum.uniq()
  end

  @spec build(attrs()) :: Dala.Plugin.t()
  def build(attrs) do
    %Dala.Plugin{
      module: attrs.module,
      name: normalize_name(attrs.name, attrs.module),
      description: attrs.description,
      schema_version: attrs.schema_version,
      plugin_version: attrs.version,
      protocol_version: attrs.protocol_version,
      native_api_version: attrs.native_api_version,
      components: attrs.components,
      permissions: attrs.permissions,
      dependencies: attrs.dependencies,
      platforms: attrs.platforms,
      capabilities: attrs.capabilities,
      events: attrs.events,
      dala_requires: attrs.dala_requires,
      state: nil,
      status: :registered,
      native_modules: attrs.native_modules,
      metadata: attrs.metadata
    }
  end
end

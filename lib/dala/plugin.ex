defmodule Dala.Plugin do
  @moduledoc """
  Behaviour and macros for self-describing component plugins.

  Plugins declare themselves declaratively, allowing Dala core to remain generic.
  Everything becomes a plugin: video, maps, charts, camera, ML views, custom renderers, AR, etc.

  ## Architecture

  Dala core knows almost nothing. Plugins self-describe through:

  - **Schema** - component metadata (props, events, capabilities)
  - **Protocol** - binary communication format (auto-generated)
  - **Native renderer** - platform-specific implementation (iOS/Android)

  This is the same pattern used by:
  - React Native Fabric
  - Flutter Engine
  - SwiftUI internals
  - Jetpack Compose runtime
  - VSCode extension host
  - Browser DOM

  ## Example (top-level DSL)

      defmodule MyApp.VideoPlugin do
        use Dala.Plugin

        component "video" do
          prop "source", :string
          prop "autoplay", :bool
          prop "controls", :bool
          prop "volume", :f32

          event "progress"
          event "ended"
          event "ready"

          native "ios", "DalaVideoView"
          native "android", "com.dala.video.VideoView"

          capability :gestures
          capability :accessibility
          capability :animation
        end
      end

  ## Example (plugin do block)

      defmodule MyApp.VideoPlugin do
        use Dala.Plugin

        plugin do
          plugin_description "Video playback plugin"

          component "video", MyApp.VideoComponent
          plugin_event "video_zoom", MyApp.Video.Events.Zoom

          plugin_native :ios, MyApp.Video.IOS
          plugin_native :android, MyApp.Video.Android

          plugin_permission :camera
          plugin_dependency {:maps, "~> 1.0"}
          plugin_platform :ios
          plugin_platform :android
        end
      end

  ## Behaviour

  Modules using `Dala.Plugin` must implement (or get defaults for) these callbacks:

  - `init(opts)` → `{:ok, state}` | `{:error, reason}` — resource allocation (required)
  - `components()` → `[Component.t()]` — declare components (required)
  - `capabilities()` → `[atom()]` — what this plugin provides (required)
  - `permissions()` → `[atom()]` — declare required permissions (optional, default `[]`)
  - `native_modules(platform)` → `[module()]` — platform-specific native modules (optional, default `[]`)
  - `dependencies()` → `[{atom(), String.t()}]` — dependency ordering (optional, default `[]`)
  - `validate_config(config)` → `:ok` | `{:error, reason}` — compile-time hooks (optional, default `:ok`)
  - `handle_event(event, payload, state)` → `{:ok, state}` | `{:error, reason}` — runtime hooks (optional, default `{:ok, state}`)
  - `cleanup(state)` → `:ok` — resource deallocation / hot reload (optional, default `:ok`)

  ## Versioning

  Plugins declare versions for compatibility. `protocol_version` defaults to
  the runtime's current UI protocol version when omitted:

      schema_version "1.0.0"
      protocol_version 4
      native_api_version "2.0.0"

  This prevents ecosystem fragmentation.

  ## Host/Runtime Separation

  Plugins should NEVER directly access:

  - BEAM internals
  - Scheduler state
  - Raw protocol sockets

  Instead:

      Plugin
         ↓
      Host API
         ↓
      Dala Runtime

  Exactly like browser extensions.

  ## Generic Node Model

  Everything becomes a generic node:

      %Dala.Node{
        type: "video",
        props: %{source: "...", autoplay: true},
        children: []
      }

  Dala core NEVER special-cases video, maps, or charts.
  The same generic lifecycle applies to all plugins:

  - create/2
  - update/2
  - layout/2
  - event/3
  - dispose/1

  Optional capabilities:
  - animate/2
  - focus/2
  - accessibility/2
  - snapshot/1
  - texture/1
  - gesture/2

  ## Universal Command Stream

  Dala core emits only generic operations:

  - CREATE_NODE
  - UPDATE_PROP
  - REMOVE_NODE
  - EMIT_EVENT
  - RUN_ANIMATION

  Plugins interpret semantics. Core stays tiny.
  """

  @type plugin_name :: atom() | String.t()
  @type component_name :: String.t()
  @type prop_name :: String.t()
  @type prop_type ::
          :string | :bool | :integer | :float | :f32 | :f64 | :color | :binary | :list | :map
  @type event_name :: String.t()
  @type capability ::
          :gestures
          | :accessibility
          | :animation
          | :textures
          | :overlay
          | :clipping
          | :touch
          | :keyboard
          | :focus
  @type platform :: :ios | :android | :web
  @type status :: :registered | :initialized | :active | :error | :unloaded

  defstruct [
    :module,
    :name,
    :description,
    :schema_version,
    :plugin_version,
    :protocol_version,
    :native_api_version,
    components: %{},
    permissions: [],
    dependencies: [],
    platforms: [],
    capabilities: [],
    events: %{},
    dala_requires: nil,
    state: nil,
    status: :registered,
    native_modules: %{},
    metadata: %{}
  ]

  # ── Behaviour ──────────────────────────────────────────────────────────────

  @doc """
  Initializes the plugin. Allocates resources, starts processes, etc.
  Returns `{:ok, state}` on success or `{:error, reason}` on failure.
  """
  @callback init(opts :: keyword()) :: {:ok, state :: term()} | {:error, reason :: term()}

  @doc """
  Returns the list of component schemas this plugin provides.
  """
  @callback components() :: [Dala.Plugin.Component.t()]

  @doc """
  Returns the list of capabilities this plugin provides.
  """
  @callback capabilities() :: [atom()]

  @doc """
  Returns the list of permissions this plugin requires.
  """
  @callback permissions() :: [atom()]

  @doc """
  Returns platform-specific native modules for the given platform.
  """
  @callback native_modules(platform :: platform()) :: [module()]

  @doc """
  Returns dependency specifications: `{plugin_name, version_requirement}`.
  """
  @callback dependencies() :: [{atom(), String.t()}]

  @doc """
  Validates plugin configuration at compile-time.
  """
  @callback validate_config(config :: map()) :: :ok | {:error, reason :: term()}

  @doc """
  Handles runtime events sent to the plugin.
  """
  @callback handle_event(event :: atom(), payload :: map(), state :: term()) ::
              {:ok, state :: term()} | {:error, reason :: term()}

  @doc """
  Cleans up resources before hot reload or unload.
  """
  @callback cleanup(state :: term()) :: :ok

  # ── use macro ──────────────────────────────────────────────────────────────

  @doc """
  Defines a new plugin module.

  ## Options

    * `:schema_version` - Plugin schema version (default: "1.0.0")
    * `:protocol_version` - Binary protocol version (default: 3)
    * `:native_api_version` - Native API version (default: "2.0.0")
    * `:platforms` - List of supported platforms (e.g. [:ios, :android])
    * `:capabilities` - List of plugin-level capabilities
    * `:dala_requires` - Dala version requirement string
    * `:metadata` - Arbitrary metadata map
  """
  defmacro __using__(opts \\ []) do
    plugin_name = opts[:name]
    plugin_version = opts[:version]
    plugin_platforms = opts[:platforms] || []
    plugin_dala_requires = opts[:dala_requires]
    plugin_capabilities = opts[:capabilities] || []
    plugin_metadata = opts[:metadata]
    default_protocol_version = Dala.Ui.Renderer.Protocol.version()

    base_quote =
      quote bind_quoted: [
              plugin_name: plugin_name,
              plugin_version: plugin_version,
              plugin_platforms: plugin_platforms,
              plugin_dala_requires: plugin_dala_requires,
              plugin_capabilities: plugin_capabilities,
              default_protocol_version: default_protocol_version
            ] do
        @behaviour Dala.Plugin

        import Dala.Plugin
        import Dala.Plugin.ComponentDSL

        @before_compile Dala.Plugin

        @plugin_opts []
        Module.register_attribute(__MODULE__, :plugin_components, accumulate: true)
        Module.register_attribute(__MODULE__, :plugin_schema_version, accumulate: false)
        Module.register_attribute(__MODULE__, :plugin_protocol_version, accumulate: false)
        Module.register_attribute(__MODULE__, :plugin_native_api_version, accumulate: false)
        Module.register_attribute(__MODULE__, :plugin_description, accumulate: false)
        Module.register_attribute(__MODULE__, :plugin_permissions, accumulate: true)
        Module.register_attribute(__MODULE__, :plugin_dependencies, accumulate: true)
        Module.register_attribute(__MODULE__, :plugin_platforms, accumulate: true)
        Module.register_attribute(__MODULE__, :plugin_native_module_decls, accumulate: true)
        Module.register_attribute(__MODULE__, :plugin_block_used, accumulate: false)
        Module.register_attribute(__MODULE__, :plugin_events, accumulate: true)

        # Plugin block declarations (from `plugin do ... end`)
        Module.register_attribute(__MODULE__, :plugin_block_components, accumulate: true)
        Module.register_attribute(__MODULE__, :plugin_block_events, accumulate: true)
        Module.register_attribute(__MODULE__, :plugin_block_natives, accumulate: true)
        Module.register_attribute(__MODULE__, :plugin_block_permissions, accumulate: true)
        Module.register_attribute(__MODULE__, :plugin_block_dependencies, accumulate: true)
        Module.register_attribute(__MODULE__, :plugin_block_platforms, accumulate: true)
        Module.register_attribute(__MODULE__, :plugin_block_description, accumulate: false)
        Module.register_attribute(__MODULE__, :plugin_inline_events, accumulate: true)

        # Metadata from use options (always set with defaults)
        @plugin_name plugin_name
        @plugin_version plugin_version
        @plugin_platforms_from_opts plugin_platforms
        @plugin_dala_requires plugin_dala_requires
        @plugin_capabilities_from_opts plugin_capabilities

        schema_version("1.0.0")
        @plugin_protocol_version default_protocol_version
        native_api_version("2.0.0")
      end

    metadata_quote =
      if plugin_metadata do
        quote bind_quoted: [plugin_metadata: plugin_metadata] do
          @plugin_metadata plugin_metadata
        end
      else
        quote do
          @plugin_metadata %{}
        end
      end

    {:__block__, [], [base_quote, metadata_quote]}
  end

  # ── Top-level DSL macros ───────────────────────────────────────────────────

  @doc """
  Defines a new component within the plugin.

  ## Example

      component "video" do
        prop "source", :string
        prop "autoplay", :bool
        prop "volume", :f32

        event "progress"
        event "ended"

        native "ios", "DalaVideoView"
        native "android", "com.dala.video.VideoView"

        capability :gestures
        capability :accessibility
      end
  """
  defmacro component(name, do: block) when is_binary(name) do
    quote do
      component_schema = %Dala.Plugin.Component{
        name: unquote(name),
        plugin: __MODULE__
      }

      Module.register_attribute(__MODULE__, :__dala_component, [])
      Module.put_attribute(__MODULE__, :__dala_component, component_schema)

      unquote(block)

      component_schema = Module.get_attribute(__MODULE__, :__dala_component)
      Module.delete_attribute(__MODULE__, :__dala_component)

      @plugin_components component_schema
    end
  end

  defmacro component(name, module) when is_atom(name) do
    quote do
      Dala.Plugin.plugin_component(unquote(name), unquote(module))
    end
  end

  defmacro component(name, module) when is_binary(name) do
    quote do
      Dala.Plugin.plugin_component(unquote(name), unquote(module))
    end
  end

  @doc """
  Sets the plugin schema version.
  """
  defmacro schema_version(version) when is_binary(version) do
    quote do
      @plugin_schema_version unquote(version)
    end
  end

  @doc """
  Sets the binary protocol version.
  """
  defmacro protocol_version(version) when is_integer(version) do
    quote do
      @plugin_protocol_version unquote(version)
    end
  end

  @doc """
  Sets the native API version.
  """
  defmacro native_api_version(version) when is_binary(version) do
    quote do
      @plugin_native_api_version unquote(version)
    end
  end

  @doc """
  Sets the plugin description.
  """
  defmacro description(text) when is_binary(text) do
    quote do
      @plugin_description unquote(text)
    end
  end

  @doc """
  Declares a permission the plugin requires.
  """
  defmacro permission(name) when is_atom(name) do
    quote do
      @plugin_permissions unquote(name)
    end
  end

  @doc """
  Declares a dependency on another plugin with a version requirement.
  """
  defmacro dependency({name, version_req}) do
    quote do
      @plugin_dependencies {unquote(name), unquote(version_req)}
    end
  end

  @doc """
  Declares platform support.
  """
  defmacro platform(name) when name in [:ios, :android, :web] do
    quote do
      @plugin_platforms unquote(name)
    end
  end

  @doc """
  Declares a native module for a specific platform.
  """
  defmacro native_module(platform, module) when platform in [:ios, :android, :web] do
    quote do
      @plugin_native_module_decls {unquote(platform), unquote(module)}
    end
  end

  # ── plugin do block DSL ────────────────────────────────────────────────────

  @doc """
  Main entry point for the plugin DSL block.

  Inside a `plugin do` block, you can declare:

  - `component :chart, MyPlugin.ChartComponent`
  - `plugin_event :chart_zoom, MyPlugin.Events.Zoom`
  - `plugin_native :ios, MyPlugin.IOS`
  - `plugin_native :android, MyPlugin.Android`
  - `plugin_permission :camera`
  - `plugin_dependency {:maps, "~> 1.0"}`
  - `plugin_platform :ios`
  - `plugin_platform :android`
  - `plugin_description "My chart plugin"`

  If `plugin do` is used, it takes precedence for those declarations.
  """
  defmacro plugin(do: block) do
    quote do
      @plugin_block_used true

      unquote(block)
    end
  end

  @doc false
  defmacro plugin_component(name, module) when is_binary(name) do
    quote do
      component_schema = %Dala.Plugin.Component{
        name: unquote(name),
        plugin: __MODULE__
      }

      @plugin_block_components {unquote(name), unquote(module), component_schema}
      @plugin_components component_schema
    end
  end

  @doc false
  defmacro plugin_component(name, module) when is_atom(name) do
    quote do
      component_name = Atom.to_string(unquote(name))

      component_schema = %Dala.Plugin.Component{
        name: component_name,
        plugin: __MODULE__
      }

      @plugin_block_components {component_name, unquote(module), component_schema}
      @plugin_components component_schema
    end
  end

  @doc false
  defmacro plugin_event(name, {:__aliases__, _, _} = module) when is_atom(name) do
    quote do
      @plugin_block_events {unquote(name), unquote(module)}
    end
  end

  defmacro plugin_event(name, payload) when is_atom(name) do
    event_mod = Dala.Plugin.Event.event_module_name(name, __MODULE__)

    quote do
      @plugin_block_events {unquote(name), unquote(event_mod)}
      @plugin_inline_events {unquote(name), unquote(Macro.escape(payload))}
    end
  end

  @doc false
  defmacro plugin_native(platform, module) when platform in [:ios, :android, :web] do
    quote do
      @plugin_block_natives {unquote(platform), unquote(module)}
      @plugin_native_module_decls {unquote(platform), unquote(module)}
    end
  end

  @doc false
  defmacro plugin_permission(name) when is_atom(name) do
    quote do
      @plugin_block_permissions unquote(name)
      @plugin_permissions unquote(name)
    end
  end

  @doc false
  defmacro plugin_dependency({name, version_req}) when is_atom(name) and is_binary(version_req) do
    quote do
      @plugin_block_dependencies {unquote(name), unquote(version_req)}
      @plugin_dependencies {unquote(name), unquote(version_req)}
    end
  end

  @doc false
  defmacro plugin_platform(name) when name in [:ios, :android, :web] do
    quote do
      @plugin_block_platforms unquote(name)
      @plugin_platforms unquote(name)
    end
  end

  @doc false
  defmacro plugin_description(text) when is_binary(text) do
    quote do
      @plugin_block_description unquote(text)
      @plugin_description unquote(text)
    end
  end

  # ── __before_compile__ ─────────────────────────────────────────────────────

  @doc """
  Macro callback - builds the full plugin struct and generates default
  behaviour implementations.
  """
  defmacro __before_compile__(_env) do
    quote do
      # ── Compute and store all derived values as module attributes ────────

      _plugin_name =
        if Module.get_attribute(__MODULE__, :plugin_name) do
          Module.get_attribute(__MODULE__, :plugin_name)
        else
          __MODULE__
        end

      Module.register_attribute(__MODULE__, :__dala_plugin_name, accumulate: false)
      Module.put_attribute(__MODULE__, :__dala_plugin_name, _plugin_name)

      _plugin_version =
        if Module.get_attribute(__MODULE__, :plugin_version) do
          Module.get_attribute(__MODULE__, :plugin_version)
        else
          nil
        end

      Module.register_attribute(__MODULE__, :__dala_plugin_version, accumulate: false)
      Module.put_attribute(__MODULE__, :__dala_plugin_version, _plugin_version)

      _dala_requires =
        if Module.get_attribute(__MODULE__, :plugin_dala_requires) do
          Module.get_attribute(__MODULE__, :plugin_dala_requires)
        else
          nil
        end

      Module.register_attribute(__MODULE__, :__dala_requires, accumulate: false)
      Module.put_attribute(__MODULE__, :__dala_dala_requires, _dala_requires)

      _native_modules_map =
        Dala.Plugin.Definition.normalize_native_modules(
          Module.get_attribute(__MODULE__, :plugin_block_used) == true,
          Module.get_attribute(__MODULE__, :plugin_block_natives) || [],
          Module.get_attribute(__MODULE__, :plugin_native_module_decls) || []
        )

      Module.register_attribute(__MODULE__, :__dala_native_modules_map, accumulate: false)
      Module.put_attribute(__MODULE__, :__dala_native_modules_map, _native_modules_map)

      _permissions_list =
        Dala.Plugin.Definition.normalize_list(
          Module.get_attribute(__MODULE__, :plugin_block_used) == true,
          Module.get_attribute(__MODULE__, :plugin_block_permissions),
          Module.get_attribute(__MODULE__, :plugin_permissions)
        )

      Module.register_attribute(__MODULE__, :__dala_permissions_list, accumulate: false)
      Module.put_attribute(__MODULE__, :__dala_permissions_list, _permissions_list)

      _dependencies_list =
        Dala.Plugin.Definition.normalize_list(
          Module.get_attribute(__MODULE__, :plugin_block_used) == true,
          Module.get_attribute(__MODULE__, :plugin_block_dependencies),
          Module.get_attribute(__MODULE__, :plugin_dependencies)
        )

      Module.register_attribute(__MODULE__, :__dala_dependencies_list, accumulate: false)
      Module.put_attribute(__MODULE__, :__dala_dependencies_list, _dependencies_list)

      _platforms_list =
        Dala.Plugin.Definition.normalize_list(
          Module.get_attribute(__MODULE__, :plugin_block_used) == true,
          Module.get_attribute(__MODULE__, :plugin_block_platforms),
          Module.get_attribute(__MODULE__, :plugin_platforms),
          merge: Module.get_attribute(__MODULE__, :plugin_platforms_from_opts) || []
        )

      Module.register_attribute(__MODULE__, :__dala_platforms_list, accumulate: false)
      Module.put_attribute(__MODULE__, :__dala_platforms_list, _platforms_list)

      _description_val =
        case Module.get_attribute(__MODULE__, :plugin_block_used) do
          true -> Module.get_attribute(__MODULE__, :plugin_block_description)
          _ -> Module.get_attribute(__MODULE__, :plugin_description)
        end

      Module.register_attribute(__MODULE__, :__dala_description_val, accumulate: false)
      Module.put_attribute(__MODULE__, :__dala_description_val, _description_val)

      _capabilities_from_opts =
        Module.get_attribute(__MODULE__, :plugin_capabilities_from_opts) || []

      _components_map =
        Dala.Plugin.Definition.normalize_components(
          Module.get_attribute(__MODULE__, :plugin_components)
        )

      Module.register_attribute(__MODULE__, :__dala_components_map, accumulate: false)
      Module.put_attribute(__MODULE__, :__dala_components_map, _components_map)

      _all_capabilities =
        Dala.Plugin.Definition.normalize_capabilities(_components_map, _capabilities_from_opts)

      Module.register_attribute(__MODULE__, :__dala_all_capabilities, accumulate: false)
      Module.put_attribute(__MODULE__, :__dala_all_capabilities, _all_capabilities)

      _metadata = Module.get_attribute(__MODULE__, :plugin_metadata) || %{}

      Module.register_attribute(__MODULE__, :__dala_metadata, accumulate: false)
      Module.put_attribute(__MODULE__, :__dala_metadata, _metadata)

      # ── Generate event struct modules ─────────────────────────────────────
      _events_map =
        case Module.get_attribute(__MODULE__, :plugin_components) do
          nil ->
            %{}

          comps ->
            Enum.reduce(comps, %{}, fn comp, acc ->
              Enum.reduce(comp.events, acc, fn evt, inner_acc ->
                if evt.payload != %{} do
                  event_atom = String.to_atom(evt.name)
                  mod = Dala.Plugin.Event.event_module_name(event_atom, __MODULE__)

                  quote do
                    Dala.Plugin.Event.expand(
                      unquote(event_atom),
                      unquote(Macro.escape(evt.payload)),
                      __MODULE__
                    )
                  end
                  |> Code.eval_quoted([], __ENV__)

                  Map.put(inner_acc, event_atom, mod)
                else
                  inner_acc
                end
              end)
            end)
        end

      # Generate event struct modules for inline events from plugin do block
      _inline_events_map =
        case Module.get_attribute(__MODULE__, :plugin_inline_events) do
          nil ->
            %{}

          inline_events ->
            Enum.reduce(inline_events, %{}, fn {evt_name, payload}, acc ->
              event_atom = evt_name
              mod = Dala.Plugin.Event.event_module_name(event_atom, __MODULE__)

              quote do
                Dala.Plugin.Event.expand(
                  unquote(event_atom),
                  unquote(Macro.escape(payload)),
                  __MODULE__
                )
              end
              |> Code.eval_quoted([], __ENV__)

              Map.put(acc, event_atom, mod)
            end)
        end

      # Merge component events and inline events
      _merged_events_map = Map.merge(_events_map, _inline_events_map)

      Module.register_attribute(__MODULE__, :__dala_events_map, accumulate: false)
      Module.put_attribute(__MODULE__, :__dala_events_map, _merged_events_map)

      # ── Plugin info struct ────────────────────────────────────────────────
      @doc false
      def __plugin_info__ do
        Dala.Plugin.Definition.build(%{
          name: @__dala_plugin_name,
          module: __MODULE__,
          version: @__dala_plugin_version,
          dala_requires: @__dala_dala_requires,
          schema_version: @plugin_schema_version,
          protocol_version: @plugin_protocol_version,
          native_api_version: @plugin_native_api_version,
          description: @__dala_description_val,
          components: @__dala_components_map,
          permissions: @__dala_permissions_list,
          dependencies: @__dala_dependencies_list,
          platforms: @__dala_platforms_list,
          capabilities: @__dala_all_capabilities,
          events: @__dala_events_map,
          native_modules: @__dala_native_modules_map,
          metadata: @__dala_metadata
        })
      end

      # ── Behaviour implementations ─────────────────────────────────────────

      @doc """
      Registers this plugin with the Dala runtime.
      """
      def register do
        Dala.Plugin.Registry.register(__plugin_info__())
      end

      @doc """
      Returns the component schema by name.
      """
      def component(name) when is_binary(name) do
        Map.get(__plugin_info__().components, name)
      end

      @doc """
      Returns all component schemas as a map.
      """
      def components do
        __plugin_info__().components
      end

      @doc """
      Returns all component schemas as a list (behaviour callback).
      """
      def components_list do
        __plugin_info__().components |> Map.values()
      end

      @doc """
      Returns the list of capabilities this plugin provides (behaviour callback).
      """
      def capabilities do
        __plugin_info__().capabilities
      end

      @doc """
      Returns the list of permissions this plugin requires (behaviour callback).
      """
      def permissions do
        __plugin_info__().permissions
      end

      @doc """
      Returns platform-specific native modules (behaviour callback).
      """
      def native_modules(platform) when platform in [:ios, :android, :web] do
        Map.get(__plugin_info__().native_modules, platform, [])
      end

      @doc """
      Returns dependency specifications (behaviour callback).
      """
      def dependencies do
        __plugin_info__().dependencies
      end

      @doc """
      Validates plugin configuration (behaviour callback, default: :ok).
      """
      def validate_config(_config), do: :ok

      @doc """
      Handles runtime events (behaviour callback, default: {:ok, state}).
      """
      def handle_event(_event, _payload, state), do: {:ok, state}

      @doc """
      Initializes the plugin (behaviour callback, default: {:ok, nil}).
      """
      def init(_opts), do: {:ok, nil}

      @doc """
      Cleans up resources (behaviour callback, default: :ok).
      """
      def cleanup(_state), do: :ok

      @doc """
      Generates the binary protocol specification for this plugin.
      """
      def generate_protocol do
        Dala.Plugin.Protocol.generate(__plugin_info__())
      end

      @doc """
      Generates the plugin manifest for native platforms.
      """
      def generate_manifest do
        Dala.Plugin.Manifest.generate(__plugin_info__())
      end

      @doc """
      Auto-registers the plugin if configured.
      """
      def __auto_register__ do
        Dala.Plugin.__auto_register_module__(__MODULE__)
      end

      # Allow user overrides of optional callbacks
      defoverridable init: 1,
                     components: 0,
                     capabilities: 0,
                     permissions: 0,
                     native_modules: 1,
                     dependencies: 0,
                     validate_config: 1,
                     handle_event: 3,
                     cleanup: 1
    end
  end

  @doc """
  Dispatches a component event to a registered plugin's `handle_event/3`
  callback with its current runtime state and persists a successful returned
  state.
  """
  @spec dispatch_event(term(), atom() | String.t(), map()) :: {:ok, term()} | {:error, term()}
  def dispatch_event(plugin_identifier, event, payload \\ %{}) do
    case Dala.Plugin.Registry.resolve(plugin_identifier) do
      {:ok, identity, plugin} ->
        state = Dala.Plugin.Registry.get_state(identity)
        module = plugin.module

        if is_atom(module) and not is_nil(module) and callback_exported?(module, :handle_event, 3) do
          try do
            case apply(module, :handle_event, [event, payload, state]) do
              {:ok, new_state} ->
                Dala.Plugin.Registry.set_state(identity, new_state)
                {:ok, new_state}

              {:error, reason} ->
                {:error, reason}

              other ->
                {:error, {:invalid_callback_return, other}}
            end
          rescue
            error -> {:error, Exception.message(error)}
          catch
            kind, reason -> {:error, {kind, reason}}
          end
        else
          {:ok, state}
        end

      {:error, :not_found} ->
        {:error, :not_registered}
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

  # ── Utility ────────────────────────────────────────────────────────────────

  require Logger

  @doc false
  @spec __auto_register_module__(module()) :: :ok
  def __auto_register_module__(module) do
    case Application.get_env(:dala, :auto_register_plugins, true) do
      false ->
        :ok

      list when is_list(list) ->
        if module in list, do: register_module_safely(module), else: :ok

      _enabled ->
        register_module_safely(module)
    end
  end

  @doc false
  @spec register_module_safely(module()) :: :ok
  def register_module_safely(module) do
    try do
      case Dala.Plugin.Registry.get_plugin(module) do
        {:ok, _plugin} ->
          :ok

        {:error, :not_found} ->
          case module.__plugin_info__() do
            %Dala.Plugin{} = plugin ->
              case Dala.Plugin.Registry.register(plugin) do
                :ok ->
                  :ok

                {:error, reason} ->
                  Logger.warning(
                    "Dala.Plugin: failed to auto-register #{inspect(module)}: #{inspect(reason)}"
                  )

                  :ok
              end

            _other ->
              :ok
          end
      end
    rescue
      error ->
        Logger.warning(
          "Dala.Plugin: skipping malformed plugin #{inspect(module)}: #{Exception.message(error)}"
        )

        :ok
    catch
      kind, reason ->
        Logger.warning(
          "Dala.Plugin: skipping malformed plugin #{inspect(module)}: #{kind} #{inspect(reason)}"
        )

        :ok
    end
  end

  @doc """
  Auto-registers plugins implementing the `Dala.Plugin` behaviour found in
  loaded applications (or an explicit `:auto_register_plugins` module list).
  """
  @spec auto_register() :: :ok
  def auto_register do
    case Application.get_env(:dala, :auto_register_plugins, true) do
      false ->
        :ok

      modules when is_list(modules) ->
        modules
        |> Enum.uniq()
        |> Enum.sort_by(&inspect/1)
        |> Enum.each(fn module ->
          if plugin_module?(module), do: register_module_safely(module)
        end)

      _enabled ->
        apps =
          Application.loaded_applications()
          |> Enum.map(fn {app, _, _} -> app end)
          |> Enum.sort()

        app_modules =
          apps
          |> Enum.flat_map(fn app ->
            try do
              Application.spec(app, :modules) || []
            rescue
              _ -> []
            end
          end)

        loaded_modules =
          :code.all_loaded()
          |> Enum.map(fn {module, _file} -> module end)

        modules =
          (app_modules ++ loaded_modules)
          |> Enum.uniq()
          |> Enum.sort_by(&inspect/1)

        Enum.each(modules, fn module ->
          if plugin_module?(module), do: register_module_safely(module)
        end)
    end

    :ok
  end

  defp plugin_module?(module) when is_atom(module) do
    try do
      attributes = module.module_info(:attributes)

      Enum.any?(attributes, fn
        {kind, behaviours} when kind in [:behaviour, :behavior] and is_list(behaviours) ->
          Dala.Plugin in behaviours

        _ ->
          false
      end) and function_exported?(module, :__plugin_info__, 0)
    rescue
      _ -> false
    catch
      _, _ -> false
    end
  end

  defp plugin_module?(_module), do: false
end

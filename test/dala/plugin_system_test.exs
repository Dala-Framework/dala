defmodule Dala.PluginSystemTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Dala.Plugin
  alias Dala.Plugin.Component
  alias Dala.Plugin.Definition
  alias Dala.Plugin.Lifecycle
  alias Dala.Plugin.Manifest
  alias Dala.Plugin.Protocol
  alias Dala.Plugin.Registry
  alias Dala.Ui.NativeView.Server

  setup do
    case Process.whereis(Registry) do
      nil -> :ok
      pid -> GenServer.stop(pid)
    end

    Process.sleep(5)
    {:ok, _pid} = Registry.start_link()
    Registry.clear()
    :ok
  end

  defmodule SharedNative do
  end

  defmodule ExplicitProtocolPlugin do
    use Dala.Plugin

    import Dala.Plugin

    protocol_version(9)

    component "explicit" do
      prop("label", :string)
    end
  end

  defmodule TopStylePlugin do
    use Dala.Plugin

    import Dala.Plugin

    description("same metadata")
    platform(:ios)
    platform(:android)
    permission(:camera)
    dependency({:base, "~> 1.0"})
    native_module(:ios, SharedNative)

    component "same_widget" do
      prop("label", :string)
      prop("count", :integer)
      event("ready")
      capability(:gestures)
      native("ios", "SameView")
    end
  end

  defmodule BlockStylePlugin do
    use Dala.Plugin

    plugin do
      plugin_description("same metadata")

      component "same_widget" do
        prop("label", :string)
        prop("count", :integer)
        event("ready")
        capability(:gestures)
        native("ios", "SameView")
      end

      plugin_native(:ios, SharedNative)
      plugin_permission(:camera)
      plugin_dependency({:base, "~> 1.0"})
      plugin_platform(:ios)
      plugin_platform(:android)
    end
  end

  defmodule NamedPlugin do
    use Dala.Plugin, name: :plugin_system_named_alias

    import Dala.Plugin

    description("named plugin")
    platform(:ios)
    platform(:android)

    component "named_widget" do
      prop("label", :string)
      capability(:gestures)
      native("ios", "NamedView")
    end

    @impl true
    def init(_opts), do: {:ok, %{initialized: true}}

    @impl true
    def cleanup(state) do
      Process.put(:plugin_system_cleanup_state, state)
      :ok
    end
  end

  defmodule ConflictA do
    use Dala.Plugin

    import Dala.Plugin

    component "shared_widget" do
      prop("label", :string)
      capability(:gestures)
    end
  end

  defmodule ConflictB do
    use Dala.Plugin

    import Dala.Plugin

    component "shared_widget" do
      prop("label", :string)
      capability(:gestures)
    end
  end

  defmodule IsolatedA do
    use Dala.Plugin

    import Dala.Plugin

    component "isolated_a_widget" do
      prop("label", :string)
      capability(:gestures)
    end
  end

  defmodule IsolatedB do
    use Dala.Plugin

    import Dala.Plugin

    component "isolated_b_widget" do
      prop("label", :string)
      capability(:gestures)
    end
  end

  defmodule NameConflictPlugin do
    use Dala.Plugin, name: :plugin_system_named_alias

    import Dala.Plugin

    component "conflict_name_widget" do
      prop("label", :string)
    end
  end

  defmodule BaseDepPlugin do
    use Dala.Plugin

    import Dala.Plugin

    schema_version("1.0.0")

    component "base_dep_widget" do
      prop("label", :string)
    end
  end

  defmodule GoodDepPlugin do
    use Dala.Plugin

    import Dala.Plugin

    dependency({BaseDepPlugin, "~> 1.0"})

    component "good_dep_widget" do
      prop("label", :string)
    end
  end

  defmodule AliasBasePlugin do
    use Dala.Plugin, name: :plugin_system_alias_dep

    import Dala.Plugin

    schema_version("1.0.0")

    component "alias_base_widget" do
      prop("label", :string)
    end
  end

  defmodule AliasDepPlugin do
    use Dala.Plugin

    import Dala.Plugin

    dependency({:plugin_system_alias_dep, "~> 1.0"})

    component "alias_dep_widget" do
      prop("label", :string)
    end
  end

  defmodule MissingDepPlugin do
    use Dala.Plugin

    import Dala.Plugin

    dependency({:plugin_system_missing_dep, "~> 1.0"})

    component "missing_dep_widget" do
      prop("label", :string)
    end
  end

  defmodule FailingInitPlugin do
    use Dala.Plugin

    import Dala.Plugin

    component "failing_init_widget" do
      prop("label", :string)
    end

    @impl true
    def init(_opts), do: {:error, :boom}
  end

  defmodule FailingCleanupPlugin do
    use Dala.Plugin

    import Dala.Plugin

    component "failing_cleanup_widget" do
      prop("label", :string)
    end

    @impl true
    def cleanup(_state), do: {:error, :cleanup_failed}
  end

  defmodule AutoGoodPlugin do
    use Dala.Plugin

    import Dala.Plugin

    component "auto_good_widget" do
      prop("label", :string)
    end
  end

  defmodule AutoBrokenPlugin do
    @behaviour Dala.Plugin

    @impl true
    def init(_opts), do: {:ok, nil}
    @impl true
    def components, do: []
    @impl true
    def capabilities, do: []
    @impl true
    def permissions, do: []
    @impl true
    def native_modules(_platform), do: []
    @impl true
    def dependencies, do: []
    @impl true
    def validate_config(_config), do: :ok
    @impl true
    def handle_event(_event, _payload, state), do: {:ok, state}
    @impl true
    def cleanup(_state), do: :ok

    def __plugin_info__, do: raise("broken plugin")
  end

  defmodule EventPlugin do
    use Dala.Plugin

    import Dala.Plugin

    platform(:ios)

    component "plugin_widget" do
      prop("value", :integer)
      capability(:gestures)
    end

    @impl true
    def init(_opts), do: {:ok, %{value: 0}}

    @impl true
    def handle_event(:set, payload, state) do
      value = Map.get(payload, :value, Map.get(payload, "value"))
      {:ok, Map.put(state || %{}, :value, value)}
    end

    def handle_event(:fail, _payload, _state), do: {:error, :nope}
  end

  describe "authoring metadata" do
    test "both DSL styles normalize to the same metadata shape" do
      top = TopStylePlugin.__plugin_info__()
      block = BlockStylePlugin.__plugin_info__()

      assert top.description == block.description
      assert Map.keys(top.components) == Map.keys(block.components)

      top_component = top.components["same_widget"]
      block_component = block.components["same_widget"]

      assert top_component.props == block_component.props
      assert top_component.events == block_component.events
      assert top_component.capabilities == block_component.capabilities
      assert top_component.natives == block_component.natives
      assert top.permissions == block.permissions
      assert top.dependencies == block.dependencies
      assert top.platforms == block.platforms
      assert top.native_modules == block.native_modules
    end

    test "named plugin records module identity and name alias" do
      info = NamedPlugin.__plugin_info__()
      assert info.module == NamedPlugin
      assert info.name == :plugin_system_named_alias
      assert NamedPlugin.components() == info.components
    end

    test "protocol version defaults to runtime protocol and explicit overrides are kept" do
      assert TopStylePlugin.__plugin_info__().protocol_version ==
               Dala.Ui.Renderer.Protocol.version()

      assert ExplicitProtocolPlugin.__plugin_info__().protocol_version == 9
    end

    test "duplicate component, prop, and event declarations are rejected" do
      info = TopStylePlugin.__plugin_info__()
      component = info.components["same_widget"]

      assert_raise ArgumentError, ~r/duplicate prop/, fn ->
        Component.add_prop(component, "label", :string)
      end

      assert_raise ArgumentError, ~r/duplicate event/, fn ->
        Component.add_event(component, "ready")
      end

      duplicate_components = [
        %Component{name: "dupe", plugin: TopStylePlugin},
        %Component{name: "dupe", plugin: TopStylePlugin}
      ]

      assert_raise ArgumentError, ~r/duplicate component/, fn ->
        Definition.normalize_components(duplicate_components)
      end
    end
  end

  describe "registry identity and indexing" do
    test "named plugins resolve by module and alias and unregister cleanly" do
      :ok = Registry.register(NamedPlugin)
      assert {:ok, plugin} = Registry.get_plugin(NamedPlugin)
      assert {:ok, ^plugin} = Registry.get_plugin(:plugin_system_named_alias)
      assert {:ok, ^plugin} = Registry.lookup_component("named_widget")
      assert {:ok, ^plugin} = Registry.get_plugin(:plugin_system_named_alias)

      assert Lifecycle.status(NamedPlugin) == :registered
      assert Lifecycle.status(:plugin_system_named_alias) == :registered

      assert :ok = Registry.unregister(:plugin_system_named_alias)
      assert {:error, :not_found} = Registry.get_plugin(NamedPlugin)
      assert {:error, :not_found} = Registry.lookup_component("named_widget")
    end

    test "component conflicts are atomic and name conflicts are rejected" do
      :ok = Registry.register(ConflictA)

      assert {:error, {:component_conflict, "shared_widget", ConflictA}} =
               Registry.register(ConflictB)

      assert {:ok, _} = Registry.lookup_component("shared_widget")
      assert {:error, :not_found} = Registry.get_plugin(ConflictB)

      :ok = Registry.register(NamedPlugin)

      assert {:error, {:name_conflict, :plugin_system_named_alias, NamedPlugin}} =
               Registry.register(NameConflictPlugin)

      assert {:error, :not_found} = Registry.get_plugin(NameConflictPlugin)
      assert {:ok, _} = Registry.get_plugin(NamedPlugin)
    end

    test "re-registration deduplicates indexes and unregister is owner-scoped" do
      :ok = Registry.register(IsolatedA)
      :ok = Registry.register(IsolatedA)

      assert Registry.components_with_capability(:gestures) == ["isolated_a_widget"]

      :ok = Registry.register(IsolatedB)

      assert Registry.components_with_capability(:gestures) == [
               "isolated_a_widget",
               "isolated_b_widget"
             ]

      assert :ok = Registry.unregister(IsolatedA)
      assert Registry.components_with_capability(:gestures) == ["isolated_b_widget"]
      assert {:error, :not_found} = Registry.lookup_component("isolated_a_widget")
      assert {:ok, _} = Registry.lookup_component("isolated_b_widget")
    end

    test "re-register preserves lifecycle status and state" do
      :ok = Registry.register(NamedPlugin)
      {:ok, _state} = Lifecycle.init(NamedPlugin)
      :ok = Lifecycle.activate(NamedPlugin)
      :ok = Registry.set_state(NamedPlugin, %{custom: true})

      :ok = Registry.register(NamedPlugin)
      assert Lifecycle.status(NamedPlugin) == :active
      assert Registry.get_state(NamedPlugin) == %{custom: true}
    end
  end

  describe "lifecycle and dependencies" do
    test "named plugin lifecycle passes state to cleanup and follows transitions" do
      :ok = Registry.register(NamedPlugin)
      assert {:ok, %{initialized: true}} = Lifecycle.init(:plugin_system_named_alias)
      assert :ok = Lifecycle.activate(:plugin_system_named_alias)
      assert :ok = Lifecycle.deactivate(:plugin_system_named_alias)
      assert Lifecycle.status(:plugin_system_named_alias) == :registered
      assert {:ok, %{initialized: true}} = Lifecycle.init(NamedPlugin)
      assert :ok = Lifecycle.cleanup(NamedPlugin)
      assert Lifecycle.status(NamedPlugin) == :unloaded
      assert Process.get(:plugin_system_cleanup_state) == %{initialized: true}
      assert Registry.get_state(NamedPlugin) == nil
    end

    test "unregistered and invalid lifecycle calls return structured errors" do
      assert {:error, :not_registered} = Lifecycle.init(NamedPlugin)
      assert {:error, :not_registered} = Lifecycle.activate(NamedPlugin)
      assert {:error, :not_registered} = Lifecycle.cleanup(NamedPlugin)
      assert {:error, :not_registered} = Lifecycle.check_dependencies(NamedPlugin)

      assert {:error, :not_registered} =
               Lifecycle.negotiate_capabilities(NamedPlugin, [:gestures])

      refute Lifecycle.supports_platform?(NamedPlugin, :ios)
      assert Lifecycle.status(NamedPlugin) == :not_registered

      :ok = Registry.register(NamedPlugin)

      assert {:error, {:invalid_transition, :registered, :active}} =
               Lifecycle.activate(NamedPlugin)

      assert {:error, {:missing, [:textures]}} =
               Lifecycle.negotiate_capabilities(NamedPlugin, [:gestures, :textures])
    end

    test "cleanup callback failure marks plugin as error" do
      :ok = Registry.register(FailingCleanupPlugin)
      {:ok, _} = Lifecycle.init(FailingCleanupPlugin)
      assert {:error, :cleanup_failed} = Lifecycle.cleanup(FailingCleanupPlugin)
      assert Lifecycle.status(FailingCleanupPlugin) == :error
    end

    test "dependencies resolve modules and aliases and block unsatisfied activation" do
      :ok = Registry.register(BaseDepPlugin)
      :ok = Registry.register(GoodDepPlugin)
      assert :ok = Lifecycle.check_dependencies(GoodDepPlugin)
      assert {:ok, _} = Lifecycle.init(GoodDepPlugin)
      assert :ok = Lifecycle.activate(GoodDepPlugin)

      :ok = Registry.register(AliasBasePlugin)
      :ok = Registry.register(AliasDepPlugin)
      assert :ok = Lifecycle.check_dependencies(AliasDepPlugin)

      :ok = Registry.register(MissingDepPlugin)
      assert {:error, {:unsatisfied, _}} = Lifecycle.check_dependencies(MissingDepPlugin)
      assert {:ok, _} = Lifecycle.init(MissingDepPlugin)
      assert {:error, {:unsatisfied, _}} = Lifecycle.activate(MissingDepPlugin)
    end

    test "bulk lifecycle reports failing plugins and cycles deterministically" do
      :ok = Registry.register(FailingInitPlugin)

      assert {:error, {FailingInitPlugin, :boom}} = Registry.init_all()

      cycle_a = %Plugin{
        module: :cycle_b,
        name: :cycle_b,
        components: %{},
        dependencies: [{:cycle_a, "~> 1.0"}]
      }

      cycle_b = %Plugin{
        module: :cycle_a,
        name: :cycle_a,
        components: %{},
        dependencies: [{:cycle_b, "~> 1.0"}]
      }

      :ok = Registry.register(cycle_a)
      :ok = Registry.register(cycle_b)

      assert {:error, {:cycle, cycle}} = Registry.resolve_dependency_order()
      assert cycle == Enum.sort([:cycle_a, :cycle_b], &(Atom.to_string(&1) <= Atom.to_string(&2)))
    end
  end

  describe "auto-registration" do
    test "explicit module list registers good plugins and skips malformed ones" do
      Application.put_env(:dala, :auto_register_plugins, [AutoGoodPlugin, AutoBrokenPlugin])

      on_exit(fn -> Application.delete_env(:dala, :auto_register_plugins) end)

      log =
        capture_log(fn ->
          assert :ok = Plugin.auto_register()
        end)

      assert {:ok, _} = Registry.get_plugin(AutoGoodPlugin)
      assert {:error, :not_found} = Registry.get_plugin(AutoBrokenPlugin)
      assert log =~ "Broken" or log =~ "broken" or log =~ "skipping malformed plugin"
    end

    test "disabled auto-registration registers nothing" do
      Application.put_env(:dala, :auto_register_plugins, false)
      on_exit(fn -> Application.delete_env(:dala, :auto_register_plugins) end)

      assert :ok = Plugin.auto_register()
      assert Registry.list_plugins() == []
    end

    test "already registered plugins are skipped and preserve status" do
      Application.put_env(:dala, :auto_register_plugins, [AutoGoodPlugin])
      on_exit(fn -> Application.delete_env(:dala, :auto_register_plugins) end)

      :ok = Registry.register(AutoGoodPlugin)
      :ok = Registry.set_status(AutoGoodPlugin, :active)

      assert :ok = Plugin.auto_register()
      assert length(Registry.list_plugins()) == 1
      assert Lifecycle.status(AutoGoodPlugin) == :active
    end

    test "enabled scanning discovers loaded plugin modules using BEAM behaviour metadata" do
      Application.put_env(:dala, :auto_register_plugins, true)
      on_exit(fn -> Application.delete_env(:dala, :auto_register_plugins) end)

      capture_log(fn ->
        assert :ok = Plugin.auto_register()
      end)

      assert {:ok, _} = Registry.get_plugin(AutoGoodPlugin)
    end
  end

  describe "manifest validation and registration" do
    defp valid_manifest do
      %{
        "schema_version" => "1.0.0",
        "protocol_version" => Protocol.current_version(),
        "native_api_version" => "2.0.0",
        "description" => "fixture",
        "permissions" => ["camera"],
        "platforms" => ["ios", "android"],
        "capabilities" => ["gestures"],
        "components" => %{"manifest_widget" => %{"ios" => "ManifestView"}},
        "capabilities_by_component" => %{"manifest_widget" => ["gestures"]},
        "metadata" => %{"plugin" => "fixture_plugin"}
      }
    end

    test "generates, validates, round-trips, and registers a manifest" do
      manifest = Manifest.generate(NamedPlugin.__plugin_info__())
      json = Manifest.to_json(NamedPlugin.__plugin_info__())

      assert :ok = Manifest.validate(manifest)
      assert {:ok, decoded} = Manifest.from_json(json)
      assert :ok = Manifest.validate(decoded)

      assert :ok = Manifest.register_from_manifest(decoded)
      assert {:ok, _plugin} = Registry.lookup_component("named_widget")
    end

    test "valid manifest registers a single plugin" do
      assert :ok = Manifest.register_from_manifest(valid_manifest())
      assert length(Registry.list_plugins()) == 1
      assert {:ok, plugin} = Registry.lookup_component("manifest_widget")
      assert plugin.module == {:manifest, "fixture_plugin"}
      assert plugin.capabilities == [:gestures]
    end

    test "invalid manifests are rejected without changing the registry" do
      assert {:error, _} = Manifest.from_json("{not json")

      before_plugins = Registry.list_plugins()
      before_components = Registry.list_components()

      invalid_manifests = [
        Map.put(valid_manifest(), "protocol_version", 3),
        Map.delete(valid_manifest(), "components"),
        Map.put(valid_manifest(), "components", %{}),
        Map.put(valid_manifest(), "components", %{"m_widget" => %{"windows" => "X"}}),
        Map.put(valid_manifest(), "components", %{"m_widget" => "bad"}),
        Map.put(valid_manifest(), "permissions", ["adversarial_permission_string"]),
        Map.put(valid_manifest(), "platforms", ["windows"]),
        Map.put(valid_manifest(), "capabilities_by_component", %{"x" => ["bogus"]}),
        Map.put(valid_manifest(), "dependencies", [%{"name" => "x", "version" => "bad"}])
      ]

      for manifest <- invalid_manifests do
        assert {:error, _reason} = Manifest.validate(manifest)
        assert {:error, _reason} = Manifest.register_from_manifest(manifest)
      end

      assert Registry.list_plugins() == before_plugins
      assert Registry.list_components() == before_components
    end

    test "manifest processing does not create atoms from untrusted strings" do
      # Warm up lazily-loaded standard library modules before measuring atoms.
      assert :ok = Manifest.validate(valid_manifest())

      manifest =
        valid_manifest()
        |> put_in(["components"], %{"adversarial_component_xyz_123" => %{"ios" => "View"}})
        |> put_in(["capabilities_by_component"], %{
          "adversarial_component_xyz_123" => ["gestures"]
        })
        |> put_in(["metadata"], %{"plugin" => "adversarial_plugin_xyz_123"})
        |> Map.put("permissions", ["adversarial_permission_xyz_123"])

      atom_count = :erlang.system_info(:atom_count)

      assert {:error, {:unknown_permission, "adversarial_permission_xyz_123"}} =
               Manifest.validate(manifest)

      assert :erlang.system_info(:atom_count) == atom_count

      valid = Map.put(manifest, "permissions", ["camera"])
      atom_count = :erlang.system_info(:atom_count)
      assert :ok = Manifest.register_from_manifest(valid)
      assert :erlang.system_info(:atom_count) == atom_count
    end
  end

  describe "protocol codecs and metadata" do
    test "reports runtime protocol version compatibility" do
      version = Dala.Ui.Renderer.Protocol.version()
      assert Protocol.current_version() == version
      assert Protocol.compatible?(version)
      refute Protocol.compatible?(version - 1)
      refute Protocol.compatible?("4")

      spec = Protocol.generate(NamedPlugin.__plugin_info__())
      assert spec.runtime_protocol_version == version
      assert spec.compatible == (NamedPlugin.__plugin_info__().protocol_version == version)
    end

    test "malformed, truncated, and unknown protocol payloads return structured errors" do
      assert {:error, :malformed_event} = Protocol.decode_event(<<0xF2, 1>>)
      assert {:error, :truncated_event} = Protocol.decode_event(<<0xF2, 4::16, "test", 1::16>>)
      assert {:error, :trailing_data} = Protocol.decode_event(<<0xF2, 4::16, "test", 0::16, 1>>)
      assert {:error, {:unsupported_type, 0xFF}} = Protocol.decode_value(0xFF, <<1>>)
      assert {:error, {:truncated_value, 0x01}} = Protocol.decode_value(0x01, <<5::16, "ab">>)
      assert {:error, {:truncated_value, 0x03}} = Protocol.decode_value(0x03, <<1>>)
      assert {:error, :truncated_map} = Protocol.decode_value(0x0A, <<1::32, 0>>)
    end

    test "decoding unknown names does not create atoms" do
      atom_count = :erlang.system_info(:atom_count)
      event_name = "adversarial_event_xyz_123"
      encoded = <<0xF2, byte_size(event_name)::16, event_name::binary, 0::16>>
      assert {:error, _reason} = Protocol.decode_event(encoded)
      assert :erlang.system_info(:atom_count) == atom_count

      field_name = "adversarial_field_xyz_123"

      event_name = "button_tap"

      encoded_field =
        <<0xF2, byte_size(event_name)::16, event_name::binary, 1::16, byte_size(field_name)::16,
          field_name::binary, 0x03, 1::signed-64>>

      atom_count = :erlang.system_info(:atom_count)
      assert {:error, _reason} = Protocol.decode_event(encoded_field)
      assert :erlang.system_info(:atom_count) == atom_count
    end

    test "valid event encoding round-trips unchanged" do
      encoded = Protocol.encode_event(:button_tap, %{x: 42, label: "go"})
      assert {:button_tap, %{x: 42, label: "go"}} = Protocol.decode_event(encoded)
    end
  end

  describe "plugin component UI events" do
    setup do
      start_supervised!(Dala.Ui.NativeView.Registry)
      :ok = Registry.register(EventPlugin)
      :ok
    end

    test "component events invoke plugin handle_event and persist state" do
      {:ok, pid} =
        Server.start(
          module: {:plugin_component, "plugin_widget"},
          id: :event_widget,
          screen_pid: self(),
          props: %{value: 0},
          platform: :no_render
        )

      on_exit(fn -> if Process.alive?(pid), do: Process.exit(pid, :kill) end)

      :ok = Server.dispatch(pid, :set, %{value: 7})

      assert_receive {:component_changed, :event_widget, {:plugin_component, "plugin_widget"}},
                     500

      assert Registry.get_state(EventPlugin) == %{value: 7}
      assert Server.render_props(pid) == %{value: 0}
      assert Process.alive?(pid)
    end

    test "failing plugin event handlers are logged and keep the component alive" do
      {:ok, pid} =
        Server.start(
          module: {:plugin_component, "plugin_widget"},
          id: :fail_widget,
          screen_pid: self(),
          props: %{value: 0},
          platform: :no_render
        )

      on_exit(fn -> if Process.alive?(pid), do: Process.exit(pid, :kill) end)
      :ok = Server.dispatch(pid, :set, %{value: 3})
      assert_receive {:component_changed, :fail_widget, {:plugin_component, "plugin_widget"}}, 500

      log =
        capture_log(fn ->
          :ok = Server.dispatch(pid, :fail, %{})

          assert_receive {:component_changed, :fail_widget, {:plugin_component, "plugin_widget"}},
                         500
        end)

      assert log =~ "failed"
      assert Registry.get_state(EventPlugin) == %{value: 3}
      assert Process.alive?(pid)
    end
  end
end

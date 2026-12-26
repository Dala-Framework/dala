defmodule Dala.PluginRefactorGuardTest do
  use ExUnit.Case, async: false

  alias Dala.Plugin
  alias Dala.Plugin.Lifecycle
  alias Dala.Plugin.Manifest
  alias Dala.Plugin.Protocol
  alias Dala.Plugin.Registry

  setup do
    case Process.whereis(Dala.Plugin.Registry) do
      nil -> :ok
      pid -> GenServer.stop(pid)
    end

    Process.sleep(10)
    {:ok, _pid} = Registry.start_link()
    Registry.clear()
    :ok
  end

  defmodule TopLevelPlugin do
    use Dala.Plugin

    import Dala.Plugin

    description("Top level style")

    platform(:ios)
    platform(:android)
    permission(:camera)
    dependency({:base, "~> 1.0"})
    native_module(:ios, TopLevelPlugin.IOS)

    component "video" do
      prop("source", :string)
      prop("autoplay", :bool, default: false)
      event("ready")
      capability(:gestures)
      native("ios", "DalaVideoView")
    end
  end

  defmodule BlockPlugin do
    use Dala.Plugin

    plugin do
      plugin_description("Block style")
      component("chart", BlockPlugin.Chart)
      plugin_native(:ios, BlockPlugin.IOS)
      plugin_native(:android, BlockPlugin.Android)
      plugin_permission(:bluetooth)
      plugin_dependency({:base, "~> 1.0"})
      plugin_platform(:ios)
      plugin_platform(:android)
    end
  end

  defmodule BasePlugin do
    use Dala.Plugin
    import Dala.Plugin

    component "base" do
      prop("id", :string)
      capability(:focus)
    end
  end

  defmodule DepPlugin do
    use Dala.Plugin
    import Dala.Plugin

    dependency({Dala.PluginRefactorGuardTest.BasePlugin, "~> 1.0"})
    platform(:ios)

    component "dep" do
      prop("name", :string)
      capability(:gestures)
    end
  end

  describe "DSL styles (task 1.1 guard)" do
    test "top-level style exposes normalized metadata" do
      info = TopLevelPlugin.__plugin_info__()
      assert %Plugin{} = info
      assert info.description == "Top level style"
      assert Map.has_key?(info.components, "video")
      assert info.components["video"].name == "video"
      assert :gestures in info.capabilities
      assert :camera in info.permissions
      assert {:base, "~> 1.0"} in info.dependencies
      assert TopLevelPlugin.native_modules(:ios) == [TopLevelPlugin.IOS]
      assert TopLevelPlugin.components() == info.components
      assert TopLevelPlugin.capabilities() == info.capabilities
    end

    test "plugin do block exposes normalized metadata" do
      info = BlockPlugin.__plugin_info__()
      assert %Plugin{} = info
      assert info.description == "Block style"
      assert Map.has_key?(info.components, "chart")
      assert :bluetooth in BlockPlugin.permissions()
      assert {:base, "~> 1.0"} in BlockPlugin.dependencies()
      assert BlockPlugin.native_modules(:ios) == [BlockPlugin.IOS]
      assert BlockPlugin.native_modules(:android) == [BlockPlugin.Android]
      assert Enum.sort(BlockPlugin.capabilities()) == Enum.sort(info.capabilities)
      assert info.events == %{}
    end
  end

  describe "registry/lifecycle/manifest/protocol (task 1.2 guard)" do
    test "register/lookup/init/activate flow" do
      :ok = Registry.register(BasePlugin)
      :ok = Registry.register(DepPlugin)

      assert {:ok, %Plugin{}} = Registry.lookup_component("base")
      assert {:ok, %Plugin{}} = Registry.lookup_component("dep")
      assert Registry.get_status(BasePlugin) == :registered
      assert Registry.get_status(DepPlugin) == :registered

      assert {:ok, nil} = Lifecycle.init(BasePlugin)
      assert {:ok, nil} = Lifecycle.init(DepPlugin)
      assert Registry.get_status(BasePlugin) == :initialized

      assert :ok = Lifecycle.activate(BasePlugin)
      assert :ok = Lifecycle.activate(DepPlugin)
      assert Registry.get_status(DepPlugin) == :active
    end

    test "dependency/capability/platform/cleanup flow" do
      :ok = Registry.register(BasePlugin)
      :ok = Registry.register(DepPlugin)
      assert {:ok, nil} = Lifecycle.init(BasePlugin)
      assert {:ok, nil} = Lifecycle.init(DepPlugin)
      assert :ok = Lifecycle.activate(BasePlugin)
      assert :ok = Lifecycle.activate(DepPlugin)

      assert Lifecycle.supports_platform?(DepPlugin, :ios)
      refute Lifecycle.supports_platform?(DepPlugin, :android)
      assert {:ok, [:gestures]} = Lifecycle.negotiate_capabilities(DepPlugin, [:gestures])

      assert {:error, {:missing, [:textures]}} =
               Lifecycle.negotiate_capabilities(DepPlugin, [:gestures, :textures])

      assert "dep" in Registry.components_with_capability(:gestures)
      assert Registry.find_by_platform(:ios) != []

      assert :ok = Lifecycle.deactivate(DepPlugin)
      assert Registry.get_status(DepPlugin) == :registered
      assert :ok = Lifecycle.cleanup(DepPlugin)
      assert Registry.get_status(DepPlugin) == :unloaded
    end

    test "manifest and protocol generation use normalized metadata" do
      info = TopLevelPlugin.__plugin_info__()
      manifest = Manifest.generate(info)
      assert manifest["description"] == "Top level style"
      assert manifest["components"]["video"]["ios"] == "DalaVideoView"
      caps = manifest["capabilities_by_component"]["video"] || []
      assert :gestures in caps or "gestures" in caps

      schema = Protocol.generate(TopLevelPlugin.__plugin_info__())
      assert %{plugin: TopLevelPlugin, field_map: %{"video" => _}} = schema
    end
  end
end

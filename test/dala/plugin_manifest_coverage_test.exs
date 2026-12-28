defmodule Dala.PluginManifestCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.Plugin
  alias Dala.Plugin.Manifest
  alias Dala.Plugin.Protocol
  alias Dala.Plugin.Registry

  defmodule ManifestCovPlugin do
    use Dala.Plugin
    import Dala.Plugin

    schema_version("1.0.0")
    protocol_version(4)
    native_api_version("1.0.0")
    description("manifest coverage")
    permission(:camera)
    platform(:ios)
    dependency({:other, "~> 1.0"})

    component "chart" do
      prop("data", :map)
      native("ios", "ChartView")
      capability(:animation)
      capability(:gestures)
    end
  end

  defp valid_manifest do
    %{
      "schema_version" => "1.0.0",
      "native_api_version" => "2.0.0",
      "protocol_version" => Protocol.current_version(),
      "description" => "ok",
      "permissions" => ["camera", :microphone],
      "platforms" => ["ios", :android],
      "capabilities" => ["gestures"],
      "capabilities_by_component" => %{"chart" => ["animation"]},
      "dependencies" => [%{"name" => "other", "version" => "~> 1.0"}],
      "components" => %{"chart" => %{"ios" => "ChartView"}},
      "native_modules" => %{"ios" => ["Module"]},
      "events" => [%{"name" => "ready", "module" => "Mod"}],
      "status" => "registered",
      "metadata" => %{"plugin" => "manifest_cov"}
    }
  end

  test "generate, to_json, write_to_file, from_json, and register" do
    plugin = ManifestCovPlugin.__plugin_info__()
    manifest = Manifest.generate(plugin)
    assert manifest["schema_version"] == "1.0.0"
    assert manifest["permissions"] == ["camera"]
    assert :animation in manifest["capabilities_by_component"]["chart"]
    assert :gestures in manifest["capabilities_by_component"]["chart"]

    json = Manifest.to_json(plugin)
    assert json =~ "ChartView"

    tmp =
      Path.join(
        System.tmp_dir!(),
        "manifest_cov_#{System.unique_integer([:positive])}/sub/manifest.json"
      )

    assert :ok == Manifest.write_to_file(plugin, tmp)
    assert File.read!(tmp) =~ "ChartView"
    File.rm_rf!(Path.dirname(Path.dirname(tmp)))

    assert {:ok, decoded} = Manifest.from_json(json)
    assert decoded["components"]["chart"]["ios"] == "ChartView"

    # invalid JSON returns Jason error
    assert {:error, _} = Manifest.from_json("{not json")

    # Ensure registry is running then register from valid manifest
    case Process.whereis(Registry) do
      nil -> {:ok, _} = Registry.start_link()
      _ -> :ok
    end

    Registry.clear()

    manifest_map = valid_manifest()
    assert :ok == Manifest.validate(manifest_map)
    assert :ok == Manifest.register_from_manifest(manifest_map)

    # fallback plugin name when metadata missing -> component names / "manifest"
    no_meta = Map.delete(manifest_map, "metadata")
    assert :ok == Manifest.validate(no_meta)
    Registry.clear()
    assert :ok == Manifest.register_from_manifest(no_meta)
  end

  test "from_json registers with capabilities map and fallback naming" do
    case Process.whereis(Registry) do
      nil -> {:ok, _} = Registry.start_link()
      _ -> :ok
    end

    Registry.clear()

    manifest = %{
      "schema_version" => "1.0.0",
      "native_api_version" => "2.0.0",
      "protocol_version" => Protocol.current_version(),
      "components" => %{"video" => %{"ios" => "VideoView"}},
      "capabilities" => %{"video" => ["gestures"]},
      "status" => :active
    }

    assert :ok == Manifest.validate(manifest)
    assert :ok == Manifest.register_from_manifest(manifest)
    assert {:ok, %Plugin{name: "video"}} = Registry.get_plugin("video")
    assert Manifest.validate(Map.put(manifest, "metadata", %{"plugin" => ""})) == :ok

    # capability/status normalization helpers via valid manifest with map/atoms/other
    assert :ok == Manifest.validate(Map.put(manifest, "status", "active"))
    assert :ok == Manifest.validate(Map.put(manifest, "status", :unloaded))
    assert :ok == Manifest.validate(Map.put(manifest, "capabilities", %{"video" => ["gestures"]}))
  end

  test "validation error branches" do
    valid = valid_manifest()

    cases = [
      {nil, {:error, :invalid_manifest}},
      {Map.put(valid, "schema_version", "bad"),
       {:error, {:invalid_version, "schema_version", "bad"}}},
      {Map.put(valid, "schema_version", 123),
       {:error, {:invalid_version, "schema_version", 123}}},
      {Map.put(valid, "protocol_version", 999),
       {:error, {:unsupported_protocol_version, 999, Protocol.current_version()}}},
      {Map.put(valid, "description", 123), {:error, {:invalid_description, 123}}},
      {Map.put(valid, "permissions", "camera"), {:error, {:invalid_permissions, "camera"}}},
      {Map.put(valid, "permissions", ["nope"]), {:error, {:unknown_permission, "nope"}}},
      {Map.put(valid, "permissions", [123]), {:error, {:unknown_permission, 123}}},
      {Map.put(valid, "permissions", [:bogus]), {:error, {:unknown_permission, :bogus}}},
      {Map.put(valid, "platforms", "ios"), {:error, {:invalid_platforms, "ios"}}},
      {Map.put(valid, "platforms", ["bogus"]), {:error, {:unknown_platform, "bogus"}}},
      {Map.put(valid, "platforms", [123]), {:error, {:unknown_platform, 123}}},
      {Map.put(valid, "platforms", [:bogus]), {:error, {:unknown_platform, :bogus}}},
      {Map.put(valid, "capabilities", "gestures"), {:error, {:invalid_capabilities, "gestures"}}},
      {Map.put(valid, "capabilities", ["bogus"]),
       {:error, {:invalid_capability, "capabilities", {:unknown_capability, "bogus"}}}},
      {Map.put(valid, "capabilities", [123]),
       {:error, {:invalid_capability, "capabilities", {:unknown_capability, 123}}}},
      {Map.put(valid, "capabilities", [:bogus]),
       {:error, {:invalid_capability, "capabilities", {:unknown_capability, :bogus}}}},
      {Map.put(valid, "capabilities", %{"chart" => "gestures"}),
       {:error, {:invalid_capabilities, "gestures"}}},
      {Map.put(valid, "capabilities", %{"chart" => ["bogus"]}),
       {:error, {:invalid_capability, "capabilities", {:unknown_capability, "bogus"}}}},
      {Map.put(valid, "capabilities_by_component", "bad"),
       {:error, {:invalid_capabilities_by_component, "bad"}}},
      {Map.put(valid, "capabilities_by_component", %{1 => []}),
       {:error, {:invalid_capabilities_component, 1}}},
      {Map.put(valid, "capabilities_by_component", %{"chart" => "bad"}),
       {:error, {:invalid_capabilities, "bad"}}},
      {Map.put(valid, "capabilities_by_component", %{"chart" => ["bogus"]}),
       {:error,
        {:invalid_capability, "capabilities_by_component", {:unknown_capability, "bogus"}}}},
      {Map.put(valid, "dependencies", "bad"), {:error, {:invalid_dependencies, "bad"}}},
      {Map.put(valid, "dependencies", [%{"name" => "x"}]),
       {:error, {:invalid_dependency, %{"name" => "x"}}}},
      {Map.put(valid, "dependencies", [%{"name" => "x", "version" => "bad"}]),
       {:error, {:invalid_dependency_version, "x", "bad"}}},
      {Map.put(valid, "components", nil), {:error, {:invalid_components, nil}}},
      {Map.put(valid, "components", %{}), {:error, {:invalid_components, :empty}}},
      {Map.put(valid, "components", %{"" => %{"ios" => "V"}}),
       {:error, {:invalid_component_name, ""}}},
      {Map.put(valid, "components", %{"chart" => "bad"}),
       {:error, {:invalid_native_mappings, "bad"}}},
      {Map.put(valid, "components", %{"chart" => %{1 => "V"}}),
       {:error, {:invalid_native_platform, 1}}},
      {Map.put(valid, "components", %{"chart" => %{"ios" => ""}}),
       {:error, {:invalid_native_class, "ios", ""}}},
      {Map.put(valid, "components", %{"chart" => %{"bogus" => "V"}}),
       {:error, {:unknown_platform, "bogus"}}},
      {Map.put(valid, "native_modules", "bad"), {:error, {:invalid_native_modules, "bad"}}},
      {Map.put(valid, "native_modules", %{"bogus" => []}),
       {:error, {:unknown_platform, "bogus"}}},
      {Map.put(valid, "native_modules", %{"ios" => "bad"}),
       {:error, {:invalid_native_modules, "ios", "bad"}}},
      {Map.put(valid, "native_modules", %{"ios" => [1]}),
       {:error, {:invalid_native_modules, "ios", [1]}}},
      {Map.put(valid, "events", "bad"), {:error, {:invalid_events, "bad"}}},
      {Map.put(valid, "events", [123]), {:error, {:invalid_event, 123}}},
      {Map.put(valid, "events", [%{"name" => "x"}]),
       {:error, {:invalid_event, %{"name" => "x"}}}},
      {Map.put(valid, "status", "bogus"), {:error, {:invalid_status, "bogus"}}},
      {Map.put(valid, "status", :bogus), {:error, {:invalid_status, :bogus}}},
      {Map.put(valid, "status", 123), {:error, {:invalid_status, 123}}}
    ]

    for {manifest, expected} <- cases do
      assert Manifest.validate(manifest) == expected
    end
  end
end

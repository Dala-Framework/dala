defmodule Dala.RendererTest do
  use ExUnit.Case, async: true
  alias Dala.Renderer
  alias Dala.Ui.Renderer.Decoder

  # Mock NIF for testing
  defmodule MockNIF do
    use Agent

    def start_link,
      do:
        Agent.start_link(
          fn ->
            %{
              calls: [],
              tap_next: 0,
              apply_patches_result: :ok,
              set_root_binary_result: :ok
            }
          end,
          name: __MODULE__
        )

    def reset,
      do:
        Agent.update(__MODULE__, fn _ ->
          %{
            calls: [],
            tap_next: 0,
            apply_patches_result: :ok,
            set_root_binary_result: :ok
          }
        end)

    def calls, do: Agent.get(__MODULE__, & &1.calls)

    def set_apply_patches_result(result),
      do: Agent.update(__MODULE__, &%{&1 | apply_patches_result: result})

    def set_root_binary_result(result),
      do: Agent.update(__MODULE__, &%{&1 | set_root_binary_result: result})

    def set_event_dispatcher(pid),
      do:
        Agent.update(__MODULE__, fn s ->
          %{s | calls: [{:set_event_dispatcher, [pid]} | s.calls]}
        end)

    def set_transition(t),
      do: Agent.update(__MODULE__, fn s -> %{s | calls: [{:set_transition, [t]} | s.calls]} end)

    def set_root_binary(b) do
      Agent.get_and_update(__MODULE__, fn s ->
        {s.set_root_binary_result, %{s | calls: [{:set_root_binary, [b]} | s.calls]}}
      end)
    end

    def apply_patches(b) do
      Agent.get_and_update(__MODULE__, fn s ->
        {s.apply_patches_result, %{s | calls: [{:apply_patches, [b]} | s.calls]}}
      end)
    end
  end

  setup do
    case MockNIF.start_link() do
      {:ok, _pid} -> :ok
      {:error, {:already_started, _pid}} -> MockNIF.reset()
    end

    :ok
  end

  setup _context do
    on_exit(fn ->
      try do
        Agent.stop(MockNIF)
      catch
        :exit, _ -> :ok
      end
    end)

    :ok
  end

  describe "render/3" do
    test "sets the event dispatcher without per-handler tap registration" do
      tree = %{type: :column, props: %{}, children: []}
      Renderer.render(tree, :android, MockNIF)
      calls = MockNIF.calls()
      assert Enum.any?(calls, fn {f, _} -> f == :set_event_dispatcher end)
      refute Enum.any?(calls, fn {f, _} -> f in [:clear_taps, :register_tap, :set_taps] end)
    end

    test "calls set_root_binary with a binary" do
      tree = %{type: :column, props: %{}, children: []}
      Renderer.render(tree, :android, MockNIF)
      assert Enum.any?(MockNIF.calls(), fn {f, _} -> f == :set_root_binary end)
    end

    test "returns {:ok, :binary_tree}" do
      tree = %{type: :column, props: %{}, children: []}
      assert {:ok, :binary_tree} = Renderer.render(tree, :android, MockNIF)
    end

    test "propagates native set_root_binary errors" do
      MockNIF.set_root_binary_result({:error, :native_rejected})
      tree = %{type: :column, props: %{}, children: []}
      assert {:error, :native_rejected} = Renderer.render(tree, :android, MockNIF)
    end
  end

  describe "render_fast/3" do
    test "sets the event dispatcher before rendering" do
      tree = %{type: :column, props: %{}, children: []}
      Renderer.render_fast(tree, :android, MockNIF)
      assert Enum.any?(MockNIF.calls(), fn {f, _} -> f == :set_event_dispatcher end)
    end

    test "calls set_root_binary with a binary" do
      tree = %{type: :column, props: %{}, children: []}
      Renderer.render_fast(tree, :android, MockNIF)
      assert Enum.any?(MockNIF.calls(), fn {f, _} -> f == :set_root_binary end)
    end

    test "returns {:ok, :binary_tree}" do
      tree = %{type: :column, props: %{}, children: []}
      assert {:ok, :binary_tree} = Renderer.render_fast(tree, :android, MockNIF)
    end
  end

  describe "render_patches/4 with field-mask patches" do
    test "sends patch_node patches via apply_patches" do
      old_tree = %{type: :text, props: %{text: "Hello"}, children: []}
      new_tree = %{type: :text, props: %{text: "World"}, children: []}

      {:ok, patches} = Renderer.render_patches(old_tree, new_tree, :android, MockNIF)
      assert length(patches) >= 1
    end

    test "sends v5 binary frame for prop-only updates" do
      old_tree = %{
        type: :text,
        props: %{text: "Hello", color: "blue", padding: 10.0},
        children: []
      }

      new_tree = %{
        type: :text,
        props: %{text: "World", color: "blue", padding: 10.0},
        children: []
      }

      {:ok, _patches} = Renderer.render_patches(old_tree, new_tree, :android, MockNIF)

      [{:apply_patches, [binary]}] =
        Enum.filter(MockNIF.calls(), fn {f, _} -> f == :apply_patches end)

      <<0xDA::8, 0xA1::8, version::little-16, 0::little-16, msg_type::8, 0::8,
        _generation::little-64, op_count::little-32, _rest::binary>> = binary

      assert version == 5
      assert msg_type == 2
      assert op_count == 1

      {:ok, [op]} = Decoder.decode_frame(binary)
      assert op.op == :patch_node
      assert op.props.text == "World"
    end

    test "sends patches via apply_patches for structural changes" do
      old_tree = %{type: :column, props: %{}, children: []}

      new_tree = %{
        type: :column,
        props: %{},
        children: [%{type: :text, props: %{text: "Hi"}, children: []}]
      }

      {:ok, patches} = Renderer.render_patches(old_tree, new_tree, :android, MockNIF)
      assert length(patches) > 0

      assert Enum.any?(patches, fn
               {:insert, _, _, _} -> true
               _ -> false
             end)

      [{:apply_patches, [binary]}] =
        Enum.filter(MockNIF.calls(), fn {f, _} -> f == :apply_patches end)

      {:ok, [op]} = Decoder.decode_frame(binary)
      assert op.op == :create_node
      assert op.node.kind == :text
    end

    test "returns empty patches when nothing changed" do
      tree = %{type: :text, props: %{text: "Same"}, children: []}
      {:ok, patches} = Renderer.render_patches(tree, tree, :android, MockNIF)
      assert patches == []
      assert MockNIF.calls() == []
    end

    test "render_patches with nil old tree sends a full tree, not a patch" do
      new_tree = %{
        type: :column,
        props: %{},
        children: [%{type: :text, props: %{text: "Hello"}, children: []}]
      }

      {:ok, patches} = Renderer.render_patches(nil, new_tree, :android, MockNIF)
      assert patches == []

      calls = MockNIF.calls()
      assert Enum.any?(calls, fn {f, _} -> f == :set_root_binary end)
      refute Enum.any?(calls, fn {f, _} -> f == :apply_patches end)

      {:set_root_binary, [binary]} = Enum.find(calls, fn {f, _} -> f == :set_root_binary end)

      <<0xDA::8, 0xA1::8, 5::little-16, 0::little-16, 1::8, 0::8, _generation::little-64,
        node_count::little-32, _::binary>> = binary

      assert node_count == 2
      assert {:ok, state} = Decoder.decode_tree(binary)
      assert map_size(state.nodes) == 2
    end

    test "render_patches with nil new tree sends remove patch" do
      old_tree = %{type: :column, props: %{}, children: []}
      {:ok, patches} = Renderer.render_patches(old_tree, nil, :android, MockNIF)
      assert length(patches) > 0

      assert Enum.any?(patches, fn
               {:remove, _} -> true
               _ -> false
             end)

      [{:apply_patches, [binary]}] =
        Enum.filter(MockNIF.calls(), fn {f, _} -> f == :apply_patches end)

      {:ok, [op]} = Decoder.decode_frame(binary)
      assert op.op == :remove
    end

    test "render_patches with deep tree produces patches for changed leaf" do
      old_tree = %{
        type: :column,
        props: %{},
        children: [
          %{
            type: :row,
            props: %{},
            children: [
              %{type: :text, props: %{text: "A"}, children: []},
              %{type: :text, props: %{text: "B"}, children: []}
            ]
          }
        ]
      }

      new_tree = %{
        type: :column,
        props: %{},
        children: [
          %{
            type: :row,
            props: %{},
            children: [
              %{type: :text, props: %{text: "A"}, children: []},
              %{type: :text, props: %{text: "Changed"}, children: []}
            ]
          }
        ]
      }

      {:ok, patches} = Renderer.render_patches(old_tree, new_tree, :android, MockNIF)
      assert length(patches) > 0
    end

    test "render_patches with type change encodes replace_node" do
      old_tree = %{type: :text, props: %{text: "Hello"}, children: []}
      new_tree = %{type: :button, props: %{text: "Hello"}, children: []}

      {:ok, patches} = Renderer.render_patches(old_tree, new_tree, :android, MockNIF)

      assert Enum.any?(patches, fn
               {:replace, _, _} -> true
               _ -> false
             end)

      [{:apply_patches, [binary]}] =
        Enum.filter(MockNIF.calls(), fn {f, _} -> f == :apply_patches end)

      {:ok, [op]} = Decoder.decode_frame(binary)
      assert op.op == :replace_node
      assert op.node.kind == :button
    end

    test "emits update_events patch when node event bindings change" do
      old_tree = %Dala.Node{
        id: "root",
        type: :button,
        props: %{text: "Same"},
        children: [],
        events: [{:tap, 1}]
      }

      new_tree = %Dala.Node{
        id: "root",
        type: :button,
        props: %{text: "Same"},
        children: [],
        events: [{:tap, 2}]
      }

      {:ok, patches} = Renderer.render_patches(old_tree, new_tree, :android, MockNIF)
      assert patches == [{:update_events, "root", [{:tap, 2}]}]

      [{:apply_patches, [binary]}] =
        Enum.filter(MockNIF.calls(), fn {f, _} -> f == :apply_patches end)

      {:ok, [op]} = Decoder.decode_frame(binary)
      assert op == %{op: :update_events, id: Dala.Node.stable_id("root"), events: [{:tap, 2}]}
    end

    test "patch not_supported falls back to full tree render" do
      MockNIF.set_apply_patches_result({:error, :not_supported})
      old_tree = %{type: :text, props: %{text: "Hello"}, children: []}
      new_tree = %{type: :text, props: %{text: "World"}, children: []}

      {:ok, patches} = Renderer.render_patches(old_tree, new_tree, :android, MockNIF)
      assert length(patches) >= 1

      calls = MockNIF.calls()
      assert Enum.any?(calls, fn {f, _} -> f == :apply_patches end)
      assert Enum.any?(calls, fn {f, _} -> f == :set_root_binary end)
    end

    test "patch error falls back to full tree render" do
      MockNIF.set_apply_patches_result({:error, :native_patch_failed})
      old_tree = %{type: :text, props: %{text: "Hello"}, children: []}
      new_tree = %{type: :text, props: %{text: "World"}, children: []}

      {:ok, _patches} = Renderer.render_patches(old_tree, new_tree, :android, MockNIF)

      calls = MockNIF.calls()
      assert Enum.any?(calls, fn {f, _} -> f == :apply_patches end)
      assert Enum.any?(calls, fn {f, _} -> f == :set_root_binary end)
    end

    test "fallback full tree failure propagates a patch_failed error" do
      MockNIF.set_apply_patches_result({:error, :not_supported})
      MockNIF.set_root_binary_result({:error, :nif_dead})
      old_tree = %{type: :text, props: %{text: "Hello"}, children: []}
      new_tree = %{type: :text, props: %{text: "World"}, children: []}

      assert {:error, {:patch_failed, :not_supported, :nif_dead}} =
               Renderer.render_patches(old_tree, new_tree, :android, MockNIF)
    end
  end

  describe "v5 binary encoding in render output" do
    test "render produces v5 binary tree header" do
      tree = %{type: :column, props: %{}, children: []}
      Renderer.render(tree, :android, MockNIF)

      {:set_root_binary, [binary]} =
        Enum.find(MockNIF.calls(), fn {f, _} -> f == :set_root_binary end)

      <<0xDA::8, 0xA1::8, version::little-16, flags::little-16, msg_type::8, reserved::8,
        _generation::little-64, node_count::little-32, _rest::binary>> = binary

      assert version == 5
      assert flags == 0
      assert msg_type == 1
      assert reserved == 0
      assert node_count == 1
    end

    test "render produces v5 binary with children" do
      tree = %{
        type: :column,
        props: %{},
        children: [
          %{type: :text, props: %{text: "Hello"}, children: []}
        ]
      }

      Renderer.render(tree, :android, MockNIF)

      {:set_root_binary, [binary]} =
        Enum.find(MockNIF.calls(), fn {f, _} -> f == :set_root_binary end)

      <<0xDA::8, 0xA1::8, 5::little-16, 0::little-16, 1::8, 0::8, _generation::little-64,
        node_count::little-32, _rest::binary>> = binary

      assert node_count == 2
    end

    test "render_fast produces v5 binary tree header" do
      tree = %{type: :column, props: %{}, children: []}
      Renderer.render_fast(tree, :android, MockNIF)

      {:set_root_binary, [binary]} =
        Enum.find(MockNIF.calls(), fn {f, _} -> f == :set_root_binary end)

      <<0xDA::8, 0xA1::8, version::little-16, 0::little-16, msg_type::8, 0::8,
        _generation::little-64, node_count::little-32, _::binary>> = binary

      assert version == 5
      assert msg_type == 1
      assert node_count == 1
    end
  end

  describe "encode helpers (v5)" do
    test "encode_frame/1 wraps patches with v5 header and exact op count" do
      patch = {:remove, "node-1"}
      binary = Renderer.encode_frame([patch])

      <<0xDA::8, 0xA1::8, version::little-16, flags::little-16, msg_type::8, reserved::8,
        _generation::little-64, op_count::little-32, opcode::8, _rest::binary>> = binary

      assert version == 5
      assert flags == 0
      assert msg_type == 2
      assert reserved == 0
      assert op_count == 1
      assert opcode == 0x02
      refute :binary.last(binary) == 0xFF
    end

    test "empty patch list produces a valid empty v5 frame" do
      binary = Renderer.encode_frame([])

      <<0xDA::8, 0xA1::8, 5::little-16, 0::little-16, 2::8, 0::8, _generation::little-64,
        0::little-32>> = binary

      assert byte_size(binary) == 20
    end

    test "encode_set_text/2 encodes opcode, hashed id, and utf8 payload" do
      binary = Renderer.encode_set_text("title", "Hello")
      <<0x06::8, id::little-64, len::little-16, text::binary-size(len)>> = binary
      assert id == Dala.Node.stable_id("title")
      assert text == "Hello"
    end

    test "encode_register_string/2 encodes opcode, string id, and payload" do
      binary = Renderer.encode_register_string(42, "hello")
      <<0x05::8, string_id::little-16, len::little-16, text::binary-size(len)>> = binary
      assert string_id == 42
      assert text == "hello"
    end

    test "encode_event/4 encodes opcode and event envelope" do
      payload = "{\"x\":1}"
      binary = Renderer.encode_event("btn", 7, 99, payload)

      <<0x08::8, target_id::little-64, event_type::8, timestamp::little-64, len::little-16,
        body::binary-size(len)>> = binary

      assert target_id == Dala.Node.stable_id("btn")
      assert event_type == 7
      assert timestamp == 99
      assert body == payload
    end

    test "encode_patch_node/3 encodes opcode, id, u64 mask, and TLV props" do
      binary = Renderer.encode_patch_node("n1", 0x0001, %{text: "Updated"})

      <<0x04::8, id::little-64, mask::little-64, 1::little-16, 1::8, len::little-16,
        text::binary-size(len)>> = binary

      assert id == Dala.Node.stable_id("n1")
      assert mask == 0x0001
      assert text == "Updated"
    end

    test "encode_frame/1 encodes update_props patch" do
      node = Dala.Node.from_map(%{type: :text, props: %{text: "Hi"}, children: []}, "n1")
      binary = Renderer.encode_frame([{:update_props, node.id, %{text: "Yo"}}])

      <<_header::binary-size(20), 0x03::8, id::little-64, _rest::binary>> = binary
      assert id == Dala.Node.stable_id(node.id)

      {:ok, [op]} = Decoder.decode_frame(binary)
      assert op.op == :update
      assert op.props.text == "Yo"
    end

    test "encode_frame/1 encodes insert patch with node record payload" do
      node = Dala.Node.from_map(%{type: :text, props: %{text: "Hi"}, children: []}, "child")
      binary = Renderer.encode_frame([{:insert, "root", 0, node}])

      <<_header::binary-size(20), 0x01::8, parent::little-64, index::little-32, id::little-64,
        kind::8, _layout_hash::little-64, _rest::binary>> = binary

      assert id == Dala.Node.stable_id("child")
      assert kind == Dala.Ui.Renderer.Protocol.kind_to_byte(:text)
      assert parent == Dala.Node.stable_id("root")
      assert index == 0

      {:ok, [op]} = Decoder.decode_frame(binary)
      assert op.op == :create_node
      assert op.parent == Dala.Node.stable_id("root")
      assert op.node.id == Dala.Node.stable_id("child")
      assert op.node.kind == :text
    end
  end

  describe "token/default resolution paths" do
    test "colors/0 exposes semantic and base palette entries" do
      colors = Renderer.colors()
      assert colors.primary == 0xFF2196F3
      assert colors.surface == 0xFFFFFFFF
      assert colors.on_surface == 0xFF212121
      assert colors.error == 0xFFF44336
      assert colors.blue_500 == 0xFF2196F3
      assert colors.gray_900 == 0xFF212121
      assert colors.transparent == 0x00000000
    end

    test "text_sizes/0 exposes the expected scale" do
      sizes = Renderer.text_sizes()
      assert sizes.xs == 12.0
      assert sizes.sm == 14.0
      assert sizes.base == 16.0
      assert sizes.lg == 18.0
      assert sizes.xl == 20.0
      assert sizes[:"2xl"] == 24.0
      assert sizes[:"3xl"] == 30.0
    end

    test "resolve_prop/2 evaluates 1-arity functions and passes through values" do
      assert Renderer.resolve_prop(fn %{n: n} -> n + 1 end, %{n: 1}) == 2
      assert Renderer.resolve_prop("hello", %{n: 1}) == "hello"
      assert Renderer.resolve_prop(42, %{}) == 42
    end

    test "theme default maps resolve semantic tokens and scaled spacing/radius" do
      theme = Dala.Theme.Theme.default()
      color_map = Dala.Theme.Theme.color_map(theme)
      spacing_map = Dala.Theme.Theme.spacing_map(theme)
      radius_map = Dala.Theme.Theme.radius_map(theme)

      assert color_map.primary == :blue_500
      assert color_map.on_primary == :white
      assert color_map.surface == :gray_800
      assert color_map.on_surface == :gray_100
      assert color_map.error == :red_500

      assert spacing_map.space_xs == 4
      assert spacing_map.space_sm == 8
      assert spacing_map.space_md == 16
      assert spacing_map.space_lg == 24
      assert spacing_map.space_xl == 32

      assert radius_map.radius_sm == 6
      assert radius_map.radius_md == 10
      assert radius_map.radius_lg == 16
      assert radius_map.radius_pill == 100
    end

    test "theme maps respect scale factors" do
      theme = Dala.Theme.Theme.build(type_scale: 1.5, space_scale: 2.0)
      spacing_map = Dala.Theme.Theme.spacing_map(theme)
      line_heights = Dala.Theme.Theme.line_height_map(theme)

      assert spacing_map.space_sm == 16
      assert spacing_map.space_md == 32
      assert line_heights.line_height_tight == 1.25
      assert line_heights.line_height_normal == 1.5
      assert line_heights.line_height_relaxed == 1.75
    end

    test "style merge/put composes defaults with overrides" do
      base = %Dala.Ui.Style{props: %{text_size: :xl, text_color: :white}}
      merged = Dala.Ui.Style.merge(base, %Dala.Ui.Style{props: %{text_color: :black, padding: 8}})

      assert merged.props == %{text_size: :xl, text_color: :black, padding: 8}
      assert Dala.Ui.Style.put(base, :padding, 16).props.padding == 16
    end
  end

  describe "edge cases" do
    test "resolve_prop passes through non-function values" do
      assert Renderer.resolve_prop(nil, %{}) == nil
      assert Renderer.resolve_prop(false, %{}) == false
      assert Renderer.resolve_prop([1, 2], %{a: 1}) == [1, 2]
    end

    test "resolve_prop evaluates function against assigns" do
      assert Renderer.resolve_prop(fn a -> a[:name] end, %{name: "Dala"}) == "Dala"
    end
  end
end

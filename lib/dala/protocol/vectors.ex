defmodule Dala.Protocol.Vectors do
  @moduledoc """
  Generates the shared binary protocol golden vectors under
  `priv/protocol/vectors/`.

  Each `.bin` file has a matching `.expected.json` describing the expected
  decoded tree or patch operations. Elixir, Rust, and native decoder tests
  consume the same fixtures.
  """

  import Bitwise

  alias Dala.Protocol.Hash
  alias Dala.Ui.Renderer.{Encoder, Protocol}

  @vectors_rel_path Path.join(["priv", "protocol", "vectors"])

  @spec dir(Path.t()) :: Path.t()
  def dir(root \\ File.cwd!()), do: Path.join(root, @vectors_rel_path)

  @spec write!(Path.t()) :: [Path.t()]
  def write!(root \\ File.cwd!()) do
    dir = dir(root)
    File.mkdir_p!(dir)

    deep_wide_tree = deep_wide_tree()
    deep_wide_bin = Encoder.encode_tree(deep_wide_tree, 7)

    all_kinds_tree = all_kinds_tree()
    all_props_tree = all_props_tree()

    base_tree = patch_base_tree()
    base_bin = Encoder.encode_tree(base_tree, 7)
    patches = patch_ops()
    frame_bin = Encoder.encode_frame(patches, 8)
    stale_generation_bin = with_generation(frame_bin, 7)

    unknown_tag_bin = unknown_tag_bin()
    wrong_version_bin = with_version(deep_wide_bin, 4)
    unknown_kind_bin = malformed_unknown_kind_bin()
    unknown_opcode_bin = malformed_unknown_opcode_bin()
    field_mask_bin = malformed_field_mask_bin()
    truncated_bin = binary_part(deep_wide_bin, 0, div(byte_size(deep_wide_bin), 2))

    vectors = [
      {"full_tree_deep_wide_v5.bin", deep_wide_bin, tree_expectation(deep_wide_tree, 7)},
      {"full_tree_all_kinds_v5.bin", Encoder.encode_tree(all_kinds_tree, 7),
       tree_expectation(all_kinds_tree, 7)},
      {"full_tree_all_props_v5.bin", Encoder.encode_tree(all_props_tree, 7),
       tree_expectation(all_props_tree, 7)},
      {"full_tree_unknown_tag_v5.bin", unknown_tag_bin, unknown_tag_expectation()},
      {"patch_ops_base_v5.bin", base_bin, tree_expectation(base_tree, 7)},
      {"patch_ops_v5.bin", frame_bin, patch_expectation(patches)},
      {"malformed_wrong_version_v5.bin", wrong_version_bin,
       %{"message" => "malformed", "error_kind" => "unsupported_version", "version" => 4}},
      {"malformed_unknown_kind_v5.bin", unknown_kind_bin,
       %{"message" => "malformed", "error_kind" => "unknown_node_kind"}},
      {"malformed_unknown_opcode_v5.bin", unknown_opcode_bin,
       %{"message" => "malformed", "error_kind" => "unknown_opcode"}},
      {"malformed_field_mask_v5.bin", field_mask_bin,
       %{"message" => "malformed", "error_kind" => "field_mask_mismatch"}},
      {"malformed_truncated_v5.bin", truncated_bin,
       %{"message" => "malformed", "error_kind" => "protocol_error"}},
      {"malformed_stale_generation_v5.bin", stale_generation_bin,
       %{
         "message" => "malformed",
         "error_kind" => "stale_generation",
         "base" => "patch_ops_base_v5.bin",
         "applied_generation" => 7
       }}
    ]

    Enum.flat_map(vectors, fn {filename, binary, expected} ->
      bin_path = Path.join(dir, filename)
      expected_path = Path.join(dir, String.replace_suffix(filename, ".bin", ".expected.json"))
      File.write!(bin_path, binary)
      File.write!(expected_path, Jason.encode!(expected, pretty: true) <> "\n")
      [bin_path, expected_path]
    end)
  end

  @spec load_all(Path.t()) :: [
          %{name: String.t(), binary: binary(), expected: map(), path: String.t()}
        ]
  def load_all(root \\ File.cwd!()) do
    dir = dir(root)

    dir
    |> Path.join("*.bin")
    |> Path.wildcard()
    |> Enum.sort()
    |> Enum.map(fn bin_path ->
      filename = Path.basename(bin_path)
      expected_path = Path.join(dir, String.replace_suffix(filename, ".bin", ".expected.json"))

      %{
        name: filename,
        path: bin_path,
        binary: File.read!(bin_path),
        expected: expected_path |> File.read!() |> Jason.decode!()
      }
    end)
  end

  defp deep_wide_tree do
    %Dala.Node{
      id: "root",
      type: :column,
      props: %{padding: 8.0, background: "blue"},
      children: [
        %Dala.Node{
          id: "header",
          type: :row,
          props: %{flex_direction: :row, justify_content: :space_between},
          children: [
            %Dala.Node{id: "title", type: :text, props: %{text: "Hello"}, children: []},
            %Dala.Node{id: "icon", type: :icon, props: %{color: "red"}, children: []}
          ]
        },
        %Dala.Node{
          id: "body",
          type: :scroll,
          props: %{flex_grow: 1.0, padding: 4.0},
          children: [
            %Dala.Node{
              id: "card",
              type: :card,
              props: %{background: "white", padding: 12.5},
              children: [
                %Dala.Node{
                  id: "leaf",
                  type: :button,
                  props: %{text: "Continue", disabled: false},
                  children: [],
                  events: [{:tap, 42}]
                }
              ]
            },
            %Dala.Node{id: "footer", type: :spacer, props: %{height: 20.5}, children: []}
          ]
        }
      ]
    }
  end

  defp all_kinds_tree do
    children =
      Protocol.kind_order()
      |> Enum.map(fn kind ->
        %Dala.Node{
          id: "kind-#{kind}",
          type: kind,
          props: %{},
          children:
            if(kind == :text,
              do: [
                %Dala.Node{
                  id: "kind-text-child",
                  type: :text,
                  props: %{text: "leaf"},
                  children: []
                }
              ],
              else: []
            )
        }
      end)

    %Dala.Node{id: "all-kinds-root", type: :column, props: %{}, children: children}
  end

  defp all_props_tree do
    node = %Dala.Node{
      id: "all-props",
      type: :dropdown_select,
      props: %{
        text: "hello",
        title: "Title",
        color: "red",
        background: "blue",
        width: 10.5,
        height: 20.5,
        padding: 4.0,
        flex_grow: 1.5,
        flex_direction: :row,
        justify_content: :space_between,
        align_items: :stretch,
        thickness: 0.5,
        fixed_size: 3.0,
        label: "Label",
        url: "https://example.com",
        placeholder: "Placeholder",
        disabled: true,
        underline: false,
        show_indicator: true,
        index: 3,
        value: "val",
        options: [%{"label" => "One", "value" => "one"}],
        spans: [%{"text" => "x"}],
        leading_actions: ["delete"],
        trailing_actions: ["more"]
      },
      children: [],
      events: all_event_bindings()
    }

    %Dala.Node{id: "all-props-root", type: :column, props: %{}, children: [node]}
  end

  defp patch_base_tree do
    %Dala.Node{
      id: "root",
      type: :column,
      props: %{},
      children: [
        %Dala.Node{
          id: "title",
          type: :text,
          props: %{text: "Hello", color: "blue", padding: 4.0},
          children: []
        },
        %Dala.Node{
          id: "btn",
          type: :button,
          props: %{text: "Tap"},
          children: [],
          events: [{:tap, 5}]
        }
      ]
    }
  end

  defp patch_ops do
    title_mask = bor(Protocol.field_mask_bit(:text), Protocol.field_mask_bit(:label))

    row_node = %Dala.Node{
      id: "row",
      type: :row,
      props: %{},
      children: [
        %Dala.Node{id: "new", type: :text, props: %{text: "New"}, children: []}
      ]
    }

    replacement = %Dala.Node{
      id: "replacement",
      type: :switch,
      props: %{disabled: true},
      children: []
    }

    [
      {:register_string, 7, "Interned"},
      {:update_props, "title", %{text: "Updated", color: "red"}},
      {:patch_node, "title", title_mask, %{text: "Masked", label: "Lbl"}},
      {:set_text, "title", "Final"},
      {:set_style, "title", %{padding: 12.5, text_interned: 7}},
      {:insert, "root", 1, row_node},
      {:replace, "btn", replacement},
      {:remove, "new"},
      {:update_events, "title", [{:tap, 101}, {:change, 102}]},
      {:event, "title", 1, 99, "payload"}
    ]
  end

  defp unknown_tag_bin do
    id = Dala.Node.stable_id("unknown_tag_node")
    layout_hash = Hash.layout_hash(:text, %{text: "Hi"}, [])
    kind_byte = Protocol.kind_to_byte(:text)
    text_tag = Protocol.property_to_tag(:text)

    IO.iodata_to_binary([
      <<0xDA, 0xA1, 5::little-16, 0::little-16, 1::8, 0::8, 7::little-64, 1::little-32>>,
      <<id::little-64, kind_byte::8, layout_hash::little-64, 2::little-16>>,
      <<99, 3::little-16, "abc">>,
      <<text_tag::8, 2::little-16, "Hi">>,
      <<0::little-16, 0::little-32>>
    ])
  end

  defp unknown_tag_expectation do
    node =
      %Dala.Node{id: "unknown_tag_node", type: :text, props: %{text: "Hi"}, children: []}

    tree_expectation(node, 7)
  end

  defp malformed_unknown_kind_bin do
    id = Dala.Node.stable_id("bad_kind")

    IO.iodata_to_binary([
      <<0xDA, 0xA1, 5::little-16, 0::little-16, 1::8, 0::8, 7::little-64, 1::little-32>>,
      <<id::little-64, 250::8, 0::little-64, 0::little-16, 0::little-16, 0::little-32>>
    ])
  end

  defp malformed_unknown_opcode_bin do
    <<0xDA, 0xA1, 5::little-16, 0::little-16, 2::8, 0::8, 7::little-64, 1::little-32, 0x7F::8>>
  end

  defp malformed_field_mask_bin do
    title_id = Dala.Node.stable_id("title")
    opcode = Protocol.opcode(:patch_node)
    mask = Protocol.field_mask_bit(:text)
    label_tag = Protocol.property_to_tag(:label)

    # Claims mask bit for text but payload carries label (tag 18).
    props = <<1::little-16, label_tag::8, 3::little-16, "Bad">>

    IO.iodata_to_binary([
      <<0xDA, 0xA1, 5::little-16, 0::little-16, 2::8, 0::8, 7::little-64, 1::little-32>>,
      <<opcode::8, title_id::little-64, mask::little-64>>,
      props
    ])
  end

  defp with_version(binary, version) do
    <<magic::binary-size(2), _old_version::binary-size(2), rest::binary>> = binary
    <<magic::binary, version::little-16, rest::binary>>
  end

  defp with_generation(binary, generation) do
    <<prefix::binary-size(8), _old_generation::little-64, rest::binary>> = binary
    <<prefix::binary, generation::little-64, rest::binary>>
  end

  defp tree_expectation(%Dala.Node{} = root, generation \\ 7) do
    nodes = collect_nodes(root, nil) |> Enum.sort_by(& &1["id"])

    %{
      "message" => "full_tree",
      "generation" => generation,
      "root_id" => Dala.Node.stable_id(root.id),
      "nodes" => nodes
    }
  end

  defp collect_nodes(%Dala.Node{} = node, parent_id) do
    id = Dala.Node.stable_id(node.id)
    children_ids = Enum.map(node.children, &Dala.Node.stable_id(&1.id))

    current = %{
      "id" => id,
      "kind" => Atom.to_string(node.type),
      "layout_hash" => Dala.Node.compute_layout_hash(node),
      "parent" => parent_id,
      "children" => children_ids,
      "props" => expected_props(node.props),
      "events" => expected_events(node.events)
    }

    [current | Enum.flat_map(node.children, &collect_nodes(&1, id))]
  end

  defp expected_events(events) when is_list(events) do
    Enum.map(events, fn {kind, reg_id} ->
      %{"kind" => Atom.to_string(kind), "reg_id" => reg_id}
    end)
  end

  defp expected_events(_), do: []

  defp patch_expectation(_patches) do
    title_id = Dala.Node.stable_id("title")
    btn_id = Dala.Node.stable_id("btn")
    root_id = Dala.Node.stable_id("root")
    row_id = Dala.Node.stable_id("row")
    new_id = Dala.Node.stable_id("new")
    replacement_id = Dala.Node.stable_id("replacement")
    title_mask = bor(Protocol.field_mask_bit(:text), Protocol.field_mask_bit(:label))

    row_layout = Hash.layout_hash(:row, %{}, [nil])
    replacement_layout = Hash.layout_hash(:switch, %{disabled: true}, [])

    ops = [
      %{"op" => "register_string", "id" => 7, "text" => "Interned"},
      %{"op" => "update", "id" => title_id, "props" => %{"text" => "Updated", "color" => "red"}},
      %{
        "op" => "patch_node",
        "id" => title_id,
        "mask" => title_mask,
        "props" => %{"text" => "Masked", "label" => "Lbl"}
      },
      %{"op" => "set_text", "id" => title_id, "text" => "Final"},
      %{
        "op" => "set_style",
        "id" => title_id,
        "props" => %{"padding" => 12.5, "text" => "Interned"}
      },
      %{
        "op" => "create_node",
        "parent" => root_id,
        "index" => 1,
        "node" => %{
          "id" => row_id,
          "kind" => "row",
          "layout_hash" => row_layout,
          "parent" => root_id,
          "children" => [new_id],
          "props" => %{},
          "events" => []
        },
        "subtree_ids" => [row_id, new_id] |> Enum.sort()
      },
      %{
        "op" => "replace_node",
        "id" => btn_id,
        "node" => %{
          "id" => replacement_id,
          "kind" => "switch",
          "layout_hash" => replacement_layout,
          "parent" => nil,
          "children" => [],
          "props" => %{"disabled" => true},
          "events" => []
        },
        "subtree_ids" => [replacement_id]
      },
      %{"op" => "remove", "id" => new_id},
      %{
        "op" => "update_events",
        "id" => title_id,
        "events" => [
          %{"kind" => "tap", "reg_id" => 101},
          %{"kind" => "change", "reg_id" => 102}
        ]
      },
      %{
        "op" => "event",
        "target_id" => title_id,
        "event_type" => 1,
        "timestamp" => 99,
        "payload" => "payload"
      }
    ]

    root_children = ["title", "row", "replacement"]

    result_nodes = [
      manual_node("root", :column, %{}, root_children, nil),
      manual_node(
        "title",
        :text,
        %{text: "Interned", color: "red", label: "Lbl", padding: 12.5},
        [],
        "root",
        [{:tap, 101}, {:change, 102}]
      ),
      manual_node("row", :row, %{}, [], "root"),
      manual_node("replacement", :switch, %{disabled: true}, [], "root")
    ]

    %{
      "message" => "patch_frame",
      "generation" => 8,
      "base" => "patch_ops_base_v5.bin",
      "ops" => ops,
      "result_root_id" => root_id,
      "result_nodes" => Enum.sort_by(result_nodes, & &1["id"])
    }
  end

  defp manual_node(id, kind, props, child_ids, parent_id, events \\ []) do
    children = Enum.map(child_ids, &Dala.Node.stable_id/1)

    %{
      "id" => Dala.Node.stable_id(id),
      "kind" => Atom.to_string(kind),
      "layout_hash" => Hash.layout_hash(kind, props, Enum.map(child_ids, fn _ -> nil end)),
      "parent" => parent_id && Dala.Node.stable_id(parent_id),
      "children" => children,
      "props" => expected_props(props),
      "events" => expected_events(events)
    }
  end

  defp all_event_bindings do
    Enum.with_index(Dala.Ui.Renderer.Protocol.event_kind_order(), 100)
    |> Enum.map(fn {kind, reg_id} -> {kind, reg_id} end)
  end

  defp expected_props(props) do
    Map.new(props, fn {key, value} -> {to_string(key), normalize_value(value)} end)
  end

  defp normalize_value(value) when is_atom(value) do
    cond do
      is_boolean(value) or is_nil(value) -> value
      true -> Atom.to_string(value)
    end
  end

  defp normalize_value(value) when is_map(value) do
    Map.new(value, fn {key, val} -> {to_string(key), normalize_value(val)} end)
  end

  defp normalize_value(value) when is_list(value), do: Enum.map(value, &normalize_value/1)
  defp normalize_value(value), do: value
end

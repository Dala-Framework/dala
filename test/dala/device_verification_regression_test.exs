defmodule Dala.DeviceVerificationRegressionTest do
  use ExUnit.Case, async: false

  alias Dala.Node
  alias Dala.Ui.Renderer.{Decoder, Encoder}

  defmodule LegacyDslScreen do
    use Dala.Spark.Dsl

    dala do
      attributes do
        attribute(:count, :integer, default: 7)
      end

      screen name: :legacy do
        column do
          text("@count")
        end
      end
    end
  end

  defmodule MockNif do
    def clear_taps, do: :ok
    def set_transition(_), do: :ok
    def set_root_binary(_), do: :ok
    def apply_patches(_), do: :ok
    def register_tap(_), do: 0
  end

  setup do
    Node.init_id_cache()
    :ok
  end

  test "cookie_from_env derives a deterministic MD5 cookie matching device shims" do
    expected = :erlang.md5("verify_app") |> Base.encode16() |> String.to_atom()
    assert Dala.Dist.cookie_from_env("DALA_TEST_UNSET_COOKIE", "verify_app") == expected
    assert Dala.Dist.cookie_from_env("DALA_TEST_UNSET_COOKIE", :verify_app) == expected
  end

  test "Node.from_map/2 accepts a list root from Spark DSL render" do
    node = Node.from_map([%{type: :text, props: %{text: "hi"}, children: []}], "root")
    assert node.type == :text
    assert node.children == []

    multi =
      Node.from_map(
        [%{type: :text, props: %{text: "a"}}, %{type: :text, props: %{text: "b"}}],
        "root"
      )

    assert multi.type == :column
    assert length(multi.children) == 2
  end

  test "encoder resolves theme color tokens and aliases text_color to wire color field" do
    Dala.Theme.set(Dala.Theme.Obsidian)

    tree = %Node{
      id: "root",
      type: :column,
      props: %{background: :background},
      children: [
        %Node{
          id: "leaf",
          type: :text,
          props: %{text: "Hello", text_color: :on_surface},
          children: []
        }
      ]
    }

    assert {:ok, state} = tree |> Encoder.encode_tree() |> Decoder.decode_tree()
    root = Map.fetch!(state.nodes, state.root_id)
    assert root.props.background == "#0D0D1A"

    leaf = state.nodes |> Map.values() |> Enum.find(&(&1.kind == :text))
    assert leaf.props.color == "#E8E6FF"
  end

  test "legacy dala block generates mount/3 with attribute defaults" do
    {:ok, socket} = LegacyDslScreen.mount(%{}, %{}, Dala.Socket.new(LegacyDslScreen))
    assert socket.assigns.count == 7
  end

  test "render_patches accepts a raw list tree from Spark DSL" do
    old_tree = %Node{id: "root", type: :text, props: %{text: "old"}, children: []}

    new_tree = [%{type: :text, props: %{text: "new"}, children: []}]

    assert {:ok, patches} =
             Dala.Ui.Renderer.render_patches(old_tree, new_tree, :ios, MockNif, :none)

    assert patches != []
  end
end

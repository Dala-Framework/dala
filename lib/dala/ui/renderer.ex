defmodule Dala.Ui.Renderer do
  @moduledoc """
  Canonical renderer for Dala UI trees.

  Serializes a component tree to a binary command stream and passes it to the
  platform NIF. Compose (Android) and SwiftUI (iOS) handle diffing and rendering.

  Binary protocol v3 details live in `guides/render_engine.md`. Encoding
  primitives are implemented in `Dala.Ui.Renderer.Encoder`.
  """

  alias Dala.Ui.Renderer.Encoder
  alias Dala.Ui.Renderer.Tokens

  @default_nif Dala.Platform.Native

  @spec render(map(), atom(), module() | atom(), atom()) :: {:ok, :binary_tree} | {:error, term()}
  def render(tree, _platform, nif \\ @default_nif, transition \\ :none) do
    nif.clear_taps()
    nif.set_transition(transition)
    node = to_node(tree, "root")
    binary = Encoder.encode_tree(node)
    nif.set_root_binary(binary)
    {:ok, :binary_tree}
  end

  @spec render_fast(Dala.Node.t() | map(), atom(), module(), atom()) :: {:ok, :binary_tree}
  def render_fast(tree, platform, nif \\ @default_nif, transition \\ :none) do
    nif.clear_taps()
    nif.set_transition(transition)
    node = to_node(tree, "root")
    {binary, _taps} = Encoder.encode_tree_with_taps(node, nif, platform, %{})
    nif.set_root_binary(binary)
    {:ok, :binary_tree}
  end

  @spec render_patches(
          Dala.Node.t() | map() | nil,
          Dala.Node.t() | map(),
          atom(),
          module(),
          atom()
        ) ::
          {:ok, [Dala.Ui.Diff.patch()]}
  def render_patches(old_tree, new_tree, _platform, nif \\ @default_nif, transition \\ :none) do
    patches = Dala.Ui.Diff.diff(old_tree, new_tree)

    if patches == [] do
      {:ok, []}
    else
      nif.set_transition(transition)
      send_patches(patches, nif)
      {:ok, patches}
    end
  end

  defp to_node(nil, _), do: nil
  defp to_node(%Dala.Node{} = node, _), do: node
  defp to_node(map, default_id), do: Dala.Node.from_map(map, default_id)

  defp send_patches(patches, nif) do
    binary = Encoder.encode_frame(patches)

    if function_exported?(nif, :apply_patches, 1) do
      try do
        nif.apply_patches(binary)
      rescue
        e ->
          Dala.Platform.Native.log("Dala.Ui.Renderer: apply_patches failed: #{inspect(e)}")
          {:error, e}
      end
    else
      Dala.Platform.Native.log("Dala.Ui.Renderer: apply_patches not available")
      {:error, :not_available}
    end
  end

  @doc "Encode a full Dala.Node tree to binary format (v3)."
  @spec encode_tree(Dala.Node.t()) :: binary()
  defdelegate encode_tree(node), to: Encoder

  @doc "Encode tree with tap handles for render_fast."
  @spec encode_tree_with_taps(Dala.Node.t(), module(), atom(), map()) :: {binary(), list()}
  defdelegate encode_tree_with_taps(node, nif, platform, ctx), to: Encoder

  @doc "Encode patches to binary frame format for the native side (v3)."
  @spec encode_frame([Dala.Diff.patch()]) :: binary()
  defdelegate encode_frame(patches), to: Encoder

  @doc "Encode a PATCH_NODE command with field mask."
  @spec encode_patch_node(String.t() | atom(), non_neg_integer(), map()) :: binary()
  defdelegate encode_patch_node(id, field_mask, changed_props), to: Encoder

  @doc "Encode a SET_TEXT command."
  @spec encode_set_text(String.t() | atom(), binary()) :: binary()
  defdelegate encode_set_text(id, text), to: Encoder

  @doc "Encode a REGISTER_STRING command."
  @spec encode_register_string(non_neg_integer(), binary()) :: binary()
  defdelegate encode_register_string(string_id, text), to: Encoder

  @doc "Encode a SET_STYLE command for style-only updates."
  @spec encode_set_style(String.t() | atom(), map()) :: binary()
  defdelegate encode_set_style(id, props), to: Encoder

  @doc "Encode an EVENT command."
  @spec encode_event(String.t() | atom(), non_neg_integer(), non_neg_integer(), binary()) ::
          binary()
  defdelegate encode_event(target_id, event_type, timestamp, payload), to: Encoder

  @doc "Compute the layout hash for a node. Delegates to `Dala.Node.compute_layout_hash/1`."
  @spec compute_layout_hash(Dala.Node.t()) :: non_neg_integer()
  defdelegate compute_layout_hash(node), to: Encoder

  @doc "Hash a node ID to a stable u64. Delegates to `Dala.Node.stable_id/1`."
  @spec hash_id(String.t() | atom()) :: non_neg_integer()
  defdelegate hash_id(id), to: Encoder

  @doc "Return the full color palette map (token → ARGB integer)."
  @spec colors() :: %{atom() => non_neg_integer()}
  defdelegate colors(), to: Tokens

  @doc "Return the text-size scale map (token → float sp)."
  @spec text_sizes() :: %{atom() => float()}
  defdelegate text_sizes(), to: Tokens

  @doc "Resolve a computed prop value (1-arity function) against assigns."
  @spec resolve_prop(term(), map()) :: term()
  defdelegate resolve_prop(value, assigns), to: Tokens
end

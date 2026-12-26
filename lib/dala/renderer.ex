defmodule Dala.Renderer do
  @moduledoc """
  Stable facade for the Dala render pipeline.

  Delegates to `Dala.Ui.Renderer` (canonical implementation) for tree/patch
  encoding and NIF dispatch. See `guides/render_engine.md` for the binary
  protocol (v3).
  """

  alias Dala.Ui.Renderer

  @default_nif Dala.Platform.Native

  @spec render(Dala.Node.t() | map(), atom(), term(), atom()) ::
          {:ok, :binary_tree} | {:error, term()}
  def render(tree, platform, nif \\ @default_nif, transition \\ :none),
    do: Renderer.render(tree, platform, nif, transition)

  @spec render_fast(Dala.Node.t() | map(), atom(), term(), atom()) ::
          {:ok, :binary_tree} | {:error, term()}
  def render_fast(tree, platform, nif \\ @default_nif, transition \\ :none),
    do: Renderer.render_fast(tree, platform, nif, transition)

  @spec render_patches(Dala.Node.t() | map() | nil, Dala.Node.t() | map(), atom(), term(), atom()) ::
          {:ok, [Dala.Diff.patch()]} | {:error, term()}
  def render_patches(old_tree, new_tree, platform, nif \\ @default_nif, transition \\ :none),
    do: Renderer.render_patches(old_tree, new_tree, platform, nif, transition)

  defdelegate encode_frame(patches), to: Renderer
  defdelegate colors(), to: Renderer
  defdelegate text_sizes(), to: Renderer
  defdelegate encode_tree(node), to: Renderer
  defdelegate encode_tree_with_taps(node, nif, platform, ctx), to: Renderer
  defdelegate encode_set_text(id, text), to: Renderer
  defdelegate encode_register_string(string_id, text), to: Renderer
  defdelegate encode_event(target_id, event_type, timestamp, payload), to: Renderer
  defdelegate encode_patch_node(id, field_mask, changed_props), to: Renderer
  defdelegate encode_set_style(id, props), to: Renderer
  defdelegate compute_layout_hash(node), to: Renderer
  defdelegate hash_id(id), to: Renderer
  defdelegate resolve_prop(value, assigns), to: Renderer
end

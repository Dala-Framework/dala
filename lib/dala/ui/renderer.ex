defmodule Dala.Ui.Renderer do
  @moduledoc """
  Canonical renderer for Dala UI trees.

  Serializes a component tree to a v5 binary command stream and passes it to
  the platform NIF. Compose (Android) and SwiftUI (iOS) handle diffing and
  rendering.

  Binary protocol v5 details live in `guides/binary_protocol.md` and
  `priv/protocol/v5.json`. Encoding primitives are implemented in the
  internal encoder module.
  """

  alias Dala.Ui.EventRegistry
  alias Dala.Ui.Renderer.Encoder
  alias Dala.Ui.Renderer.Tokens

  @default_nif Dala.Platform.Native

  @spec render(map() | Dala.Node.t() | nil, atom(), module() | atom(), atom()) ::
          {:ok, :binary_tree} | {:error, term()}
  def render(tree, platform, nif \\ @default_nif, transition \\ :none),
    do: render(tree, platform, nif, transition, 1)

  @spec render(map() | Dala.Node.t() | nil, atom(), module() | atom(), atom(), pos_integer()) ::
          {:ok, :binary_tree} | {:error, term()}
  def render(tree, _platform, nif, transition, generation) do
    {prepared, _registry, generation} = ensure_prepared(tree, generation)
    maybe_set_dispatcher(nif)
    nif.set_transition(transition)
    node = to_node(prepared, "root")
    binary = Encoder.encode_tree(node, generation)

    case call_nif(fn -> nif.set_root_binary(binary) end) do
      :ok -> {:ok, :binary_tree}
      {:error, reason} -> {:error, reason}
    end
  end

  @spec render_fast(Dala.Node.t() | map(), atom(), module(), atom()) ::
          {:ok, :binary_tree} | {:error, term()}
  def render_fast(tree, platform, nif \\ @default_nif, transition \\ :none) do
    render(tree, platform, nif, transition)
  end

  @spec render_patches(
          Dala.Node.t() | map() | nil,
          Dala.Node.t() | map() | nil,
          atom(),
          module(),
          atom()
        ) ::
          {:ok, [Dala.Ui.Diff.patch()]} | {:error, term()}
  def render_patches(
        old_tree,
        new_tree,
        platform,
        nif \\ @default_nif,
        transition \\ :none
      ),
      do: render_patches(old_tree, new_tree, platform, nif, transition, 1)

  @spec render_patches(
          Dala.Node.t() | map() | nil,
          Dala.Node.t() | map() | nil,
          atom(),
          module(),
          atom(),
          pos_integer()
        ) ::
          {:ok, [Dala.Ui.Diff.patch()]} | {:error, term()}
  def render_patches(nil, nil, _platform, _nif, _transition, _generation), do: {:ok, []}

  def render_patches(nil, new_tree, platform, nif, transition, generation) do
    case render(new_tree, platform, nif, transition, generation) do
      {:ok, :binary_tree} -> {:ok, []}
      {:error, reason} -> {:error, reason}
    end
  end

  def render_patches(old_tree, nil, _platform, nif, _transition, generation) do
    old_node = to_node(old_tree, "root")
    patches = Dala.Ui.Diff.diff(old_node, nil)
    nif.set_transition(:none)
    binary = Encoder.encode_frame(patches, generation)
    maybe_set_dispatcher(nif)

    case call_nif(fn -> nif.apply_patches(binary) end) do
      :ok -> {:ok, patches}
      {:error, reason} -> {:error, reason}
    end
  end

  def render_patches(old_tree, new_tree, platform, nif, transition, generation) do
    {prepared_new, _registry, generation} = ensure_prepared(new_tree, generation)
    new_node = to_node(prepared_new, "root")
    old_node = to_node(old_tree, "root")
    patches = Dala.Ui.Diff.diff(old_node, new_node)

    if patches == [] do
      {:ok, []}
    else
      maybe_set_dispatcher(nif)
      nif.set_transition(transition)
      binary = Encoder.encode_frame(patches, generation)

      case call_nif(fn -> nif.apply_patches(binary) end) do
        :ok ->
          {:ok, patches}

        {:error, reason} ->
          log_warning(
            "Dala.Ui.Renderer: apply_patches failed: #{inspect(reason)}; falling back to full tree render"
          )

          case render(prepared_new, platform, nif, transition, generation) do
            {:ok, :binary_tree} -> {:ok, patches}
            {:error, full_reason} -> {:error, {:patch_failed, reason, full_reason}}
          end
      end
    end
  end

  defp ensure_prepared(tree, generation) when is_nil(tree) do
    {tree, %{}, generation}
  end

  defp ensure_prepared(tree, generation) do
    if has_event_props?(tree) do
      EventRegistry.prepare_tree(
        tree,
        %{screen_pid: self(), screen_module: nil, component_chain: []},
        generation
      )
    else
      {tree, %{}, generation}
    end
  end

  defp has_event_props?(list) when is_list(list), do: Enum.any?(list, &has_event_props?/1)

  defp has_event_props?(%Dala.Node{props: props, children: children}) do
    event_props?(props) or Enum.any?(children, &has_event_props?/1)
  end

  defp has_event_props?(%{type: _, props: props} = node) do
    children = Map.get(node, :children, [])
    event_props?(props) or Enum.any?(children, &has_event_props?/1)
  end

  defp has_event_props?(_), do: false

  defp event_props?(props) when is_map(props) do
    Enum.any?(EventRegistry.event_prop_keys(), fn key ->
      value = Map.get(props, key)
      not is_nil(value)
    end)
  end

  defp event_props?(_), do: false

  defp maybe_set_dispatcher(nif) do
    if is_atom(nif) and function_exported?(nif, :set_event_dispatcher, 1) do
      nif.set_event_dispatcher(self())
    end

    :ok
  rescue
    _ -> :ok
  catch
    _, _ -> :ok
  end

  defp log_warning(message) do
    try do
      Dala.Platform.Native.log(message)
    rescue
      _ -> :logger.warning(message)
    catch
      _, _ -> :logger.warning(message)
    end
  end

  defp call_nif(fun) do
    try do
      case fun.() do
        :ok -> :ok
        {:ok, _value} -> :ok
        {:error, reason} -> {:error, reason}
        other -> {:error, {:unexpected_nif_result, other}}
      end
    rescue
      exception ->
        {:error, {:nif_exception, Exception.message(exception)}}
    catch
      kind, reason ->
        {:error, {:nif_error, {kind, reason}}}
    end
  end

  defp to_node(nil, _), do: nil
  defp to_node(%Dala.Node{} = node, _), do: node
  defp to_node(map, default_id), do: Dala.Node.from_map(map, default_id)

  @doc "Encode a full Dala.Node tree to binary format (v5)."
  @spec encode_tree(Dala.Node.t(), non_neg_integer()) :: binary()
  defdelegate encode_tree(node, generation \\ 1), to: Encoder

  @doc "Encode tree with tap handles for render_fast (compatibility)."
  @spec encode_tree_with_taps(Dala.Node.t(), module(), atom(), map()) :: {binary(), list()}
  defdelegate encode_tree_with_taps(node, nif, platform, ctx), to: Encoder

  @doc "Encode patches to binary frame format for the native side (v5)."
  @spec encode_frame([Dala.Diff.patch()], non_neg_integer()) :: binary()
  defdelegate encode_frame(patches, generation \\ 1), to: Encoder

  @doc "Encode an UPDATE_EVENTS command."
  @spec encode_update_events(String.t() | atom(), list()) :: binary()
  defdelegate encode_update_events(id, events), to: Encoder

  @doc "Encode a PATCH_NODE command with a 64-bit field mask."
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

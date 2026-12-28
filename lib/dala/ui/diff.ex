defmodule Dala.Ui.Diff do
  import Bitwise

  @moduledoc """
  Diff engine for incremental UI updates.

  Compares two UI trees (as `Dala.Node` structs) and produces a minimal
  set of patches to transform the old tree into the new tree.

  ## Patch format

  Patches are tuples tagged with an action:

      {:replace, id, node}           # Replace entire node
      {:update_props, id, props}     # Update props on existing node (full replacement)
      {:patch_node, id, mask, props}  # Patch only changed fields (field-mask based)
      {:update_events, id, events}  # Replace event bindings for the node
      {:insert, parent_id, index, node}  # Insert new node
      {:remove, id}                  # Remove node

  ## Usage

      old_tree = Dala.Node.from_map(old_map, "root")
      new_tree = Dala.Node.from_map(new_map, "root")
      patches = Dala.Diff.diff(old_tree, new_tree)

  ## Node identity

  Nodes are identified by the `:id` field in `Dala.Node`. This must be
  stable across renders for proper reconciliation.

  ## Field masks

  When only a few props change, `{:patch_node, id, mask, props}` is emitted
  instead of `{:update_props, id, props}`. The mask is a 64-bit bitmask
  where bit `tag - 1` corresponds to the canonical protocol property tag.
  If any changed prop has no canonical tag, a value is removed, or more
  than half the known fields changed, a full `{:update_props, ...}` is sent.
  """

  alias Dala.Ui.Renderer.Protocol

  @type node_id :: String.t() | atom()

  @type patch ::
          {:replace, node_id(), Dala.Node.t()}
          | {:update_props, node_id(), map()}
          | {:patch_node, node_id(), non_neg_integer(), map()}
          | {:update_events, node_id(), [{atom(), non_neg_integer()}]}
          | {:insert, node_id(), non_neg_integer(), Dala.Node.t()}
          | {:remove, node_id()}

  @doc """
  Compute the diff between two UI trees.

  Returns a list of patches to transform `old_tree` into `new_tree`.
  Trees can be either `Dala.Node` structs or raw maps (as produced by
  `Dala.Ui.Widgets` / `render/1`).
  """
  @spec diff(Dala.Node.t() | map() | nil, Dala.Node.t() | map() | nil) :: [patch()]
  def diff(nil, %Dala.Node{id: id} = new), do: [{:replace, id, new}]
  def diff(nil, %{} = new_map), do: diff_map(nil, new_map)
  def diff(%Dala.Node{id: id}, nil), do: [{:remove, id}]
  def diff(%{} = old_map, nil), do: diff_map(old_map, nil)
  def diff(%Dala.Node{id: id} = old, %Dala.Node{id: id} = new), do: do_diff(old, new)

  def diff(%Dala.Node{id: old_id} = _old, %Dala.Node{id: new_id} = new) do
    # Different IDs at root level - full replacement via remove + insert
    [{:remove, old_id}, {:insert, :root, 0, %Dala.Node{new | id: new_id}}]
  end

  def diff(%Dala.Node{} = old, %{} = new_map),
    do: do_diff(old, Dala.Node.from_map(new_map, "root"))

  def diff(%{} = old_map, %Dala.Node{} = new),
    do: do_diff(Dala.Node.from_map(old_map, "root"), new)

  def diff(%{} = old_map, %{} = new_map), do: diff_map(old_map, new_map)

  # Map-based diff entry points — convert to Nodes for the diff algorithm.
  defp diff_map(nil, %{} = new_map) do
    new_node = Dala.Node.from_map(new_map, "root")
    [{:replace, new_node.id, new_node}]
  end

  defp diff_map(%{} = old_map, nil) do
    old_node = Dala.Node.from_map(old_map, "root")
    [{:remove, old_node.id}]
  end

  defp diff_map(%{} = old_map, %{} = new_map) do
    old_node = Dala.Node.from_map(old_map, "root")
    new_node = Dala.Node.from_map(new_map, "root")
    do_diff(old_node, new_node)
  end

  # Same node - check for changes
  defp do_diff(%Dala.Node{id: _id, type: type} = old, %Dala.Node{type: type} = new) do
    props_patches = diff_props(old, new)
    events_patches = diff_events(old, new)
    children_patches = diff_children(old, new)
    props_patches ++ events_patches ++ children_patches
  end

  defp do_diff(%Dala.Node{id: id} = _old, %Dala.Node{} = new) do
    # Different type - full replacement
    [{:replace, id, new}]
  end

  defp diff_events(%Dala.Node{id: id, events: old_events}, %Dala.Node{events: new_events}) do
    old_events = old_events || []
    new_events = new_events || []

    if old_events == new_events do
      []
    else
      [{:update_events, id, new_events}]
    end
  end

  # Props diff - use field-mask based patching when few fields changed,
  # full update when many fields changed
  defp diff_props(%Dala.Node{id: id, props: old_props}, %Dala.Node{props: new_props}) do
    old_props = if is_map(old_props), do: old_props, else: %{}
    new_props = if is_map(new_props), do: new_props, else: %{}

    if old_props == new_props do
      []
    else
      {mask, changed} = compute_field_mask(old_props, new_props)

      known_count =
        Enum.count(new_props, fn {key, _value} -> Protocol.property_to_tag(key) != nil end)

      changed_count = map_size(changed)

      untagged_changed? =
        Enum.any?(Map.keys(changed), fn key -> Protocol.field_mask_bit(key) == 0 end)

      removed? = Enum.any?(changed, fn {_key, value} -> is_nil(value) end)

      if untagged_changed? or removed? or
           (known_count > 0 and changed_count > known_count / 2) do
        [{:update_props, id, new_props}]
      else
        [{:patch_node, id, mask, changed}]
      end
    end
  end

  @doc """
  Compute a field mask and changed props map from old and new props.

  Returns a `{mask, changed_map}` tuple where `mask` is a 64-bit bitmask
  using canonical protocol tags (`1 <<< (tag - 1)`) and `changed_map`
  contains only the props that differ.
  """
  @spec compute_field_mask(map(), map()) :: {non_neg_integer(), map()}
  def compute_field_mask(old_props, new_props) when is_map(old_props) and is_map(new_props) do
    all_keys = MapSet.union(MapSet.new(Map.keys(old_props)), MapSet.new(Map.keys(new_props)))

    Enum.reduce(all_keys, {0, %{}}, fn key, {mask, changed} ->
      old_val = Map.get(old_props, key)
      new_val = Map.get(new_props, key)

      if old_val != new_val do
        bit = Protocol.field_mask_bit(key)
        {mask ||| bit, Map.put(changed, key, new_val)}
      else
        {mask, changed}
      end
    end)
  end

  # Children diff with keyed reconciliation — single pass over new children
  # plus a single pass over old children for removals.
  defp diff_children(%Dala.Node{id: parent_id, children: old_children}, %Dala.Node{
         children: new_children
       }) do
    old_map = Map.new(old_children, &{&1.id, &1})
    new_map = Map.new(new_children, &{&1.id, &1})
    old_ids = MapSet.new(Map.keys(old_map))
    new_ids = MapSet.new(Map.keys(new_map))

    # Removed: in old but not in new
    removed_ids = MapSet.difference(old_ids, new_ids)
    removed_patches = Enum.map(removed_ids, fn id -> {:remove, id} end)

    # Inserted + existing: single pass over new children with index
    {insert_patches, update_patches} =
      new_children
      |> Enum.with_index()
      |> Enum.reduce({[], []}, fn {child, index}, {inserts, updates} ->
        case Map.get(old_map, child.id) do
          nil ->
            {[{:insert, parent_id, index, child} | inserts], updates}

          old_node ->
            {inserts, updates ++ diff(old_node, child)}
        end
      end)

    removed_patches ++ Enum.reverse(insert_patches) ++ update_patches
  end
end

defmodule Dala.Ui.EventRegistry do
  @moduledoc false
  # Builds generation-scoped native event registrations from a render tree.
  #
  # Wire payloads carry only a monotonically allocated `reg_id` and canonical
  # event kind per node. The address/target mapping lives here (BEAM state) so
  # the Rust bridge never stores BEAM terms across NIF calls.

  alias Dala.Event.{Address, Target}

  require Logger

  @counter_key {__MODULE__, :counters}

  @canonical_event_props %{
    on_tap: :tap,
    on_change: :change,
    on_action: :action,
    on_dismiss: :dismiss,
    on_focus: :focus,
    on_blur: :blur,
    on_submit: :submit,
    on_select: :select,
    on_compose: :compose,
    on_long_press: :long_press,
    on_double_tap: :double_tap,
    on_swipe: :swipe,
    on_swipe_left: :swipe_left,
    on_swipe_right: :swipe_right,
    on_swipe_up: :swipe_up,
    on_swipe_down: :swipe_down,
    on_scroll: :scroll,
    on_drag: :drag,
    on_pinch: :pinch,
    on_rotate: :rotate,
    on_pointer_move: :pointer_move,
    on_scroll_began: :scroll_began,
    on_scroll_ended: :scroll_ended,
    on_scroll_settled: :scroll_settled,
    on_top_reached: :top_reached,
    on_scrolled_past: :scrolled_past,
    on_end_reached: :end_reached
  }

  @alias_event_props %{
    # Compatibility aliases from the legacy event prop names.
    on_toggle: :change,
    on_page_change: :change,
    on_tab_select: :select,
    on_press: :tap,
    on_refresh: :tap,
    on_remove: :tap,
    on_leading: :tap,
    on_action_press: :action
  }

  @event_props Map.merge(@canonical_event_props, @alias_event_props)

  @type registry :: %{non_neg_integer() => map()}

  @doc "Map an event prop key to its canonical event kind."
  @spec event_kind_for_prop(atom()) :: atom() | nil
  def event_kind_for_prop(prop), do: Map.get(@event_props, prop)

  @doc "All event prop keys accepted by the registry."
  @spec event_prop_keys() :: [atom()]
  def event_prop_keys, do: Map.keys(@event_props)

  @doc "Allocate the next globally monotonic render generation."
  @spec next_generation() :: pos_integer()
  def next_generation, do: next_counter(1)

  @doc "Allocate the next globally monotonic event registration id."
  @spec next_reg_id() :: pos_integer()
  def next_reg_id, do: next_counter(2)

  @doc "Reset counters (test helper only)."
  @spec reset_counters() :: :ok
  def reset_counters do
    :persistent_term.erase(@counter_key)
    :ok
  end

  @doc """
  Prepare a render tree for protocol v5 encoding.

  Returns `{prepared_tree, registry, generation}` where event props are
  stripped from node props and replaced with `{event_kind, reg_id}` bindings in
  `node.events` (or `:events` on map nodes). `registry` maps each `reg_id` to
  `%{address: %Dala.Event.Address{}, target_pid: pid, kind: event_kind}`.
  """
  @spec prepare_tree(term(), map(), pos_integer() | nil) ::
          {term(), registry(), pos_integer()}
  def prepare_tree(tree, scope \\ %{}, generation \\ nil) do
    generation = generation || next_generation()
    scope = normalize_scope(scope)

    {prepared, registry} =
      case walk(tree, scope, generation, %{}) do
        {result, reg} -> {result, reg}
      end

    {prepared, registry, generation}
  end

  @doc "Look up a registration by id."
  @spec resolve(registry(), non_neg_integer()) :: {:ok, map()} | :error
  def resolve(registry, reg_id) when is_map(registry) and is_integer(reg_id) do
    Map.fetch(registry, reg_id)
  end

  def resolve(_registry, _reg_id), do: :error

  defp normalize_scope(scope) do
    %{
      screen:
        Map.get(scope, :screen) || Map.get(scope, :screen_module) ||
          Map.get(scope, :screen_pid),
      screen_pid: Map.get(scope, :screen_pid),
      component_chain: Map.get(scope, :component_chain, []),
      component_path: Map.get(scope, :component_path, [])
    }
  end

  defp next_counter(index) do
    counters = ensure_counters()
    :atomics.add_get(counters, index, 1)
  end

  defp ensure_counters do
    case :persistent_term.get(@counter_key, nil) do
      nil ->
        counters = :atomics.new(2, [])
        :persistent_term.put(@counter_key, counters)
        counters

      counters ->
        counters
    end
  end

  defp walk(tree, scope, generation, registry) when is_list(tree) do
    Enum.map_reduce(tree, registry, fn node, acc ->
      walk(node, scope, generation, acc)
    end)
  end

  defp walk(%Dala.Node{} = node, scope, generation, registry) do
    {children, registry} =
      Enum.map_reduce(node.children, registry, fn child, acc ->
        walk(child, scope, generation, acc)
      end)

    {events, props, registry} =
      prepare_node_events(node.type, node.props, node.events, scope, generation, registry)

    updated = %{node | props: props, children: children, events: events}
    {updated, registry}
  end

  defp walk(%{type: type} = node, scope, generation, registry) do
    children = Map.get(node, :children, [])

    {children, registry} =
      Enum.map_reduce(children, registry, fn child, acc ->
        walk(child, scope, generation, acc)
      end)

    props = Map.get(node, :props, %{})

    {events, props, registry} =
      prepare_node_events(type, props, Map.get(node, :events, []), scope, generation, registry)

    updated =
      node
      |> Map.put(:props, props)
      |> Map.put(:children, children)
      |> Map.put(:events, events)

    {updated, registry}
  end

  defp walk(other, _scope, _generation, registry), do: {other, registry}

  defp prepare_node_events(_type, props, existing_events, _scope, _generation, registry)
       when not is_map(props) do
    {existing_events, props, registry}
  end

  defp prepare_node_events(type, props, existing_events, scope, generation, registry) do
    # Already prepared nodes (from an earlier Screen pass) keep their bindings.
    if existing_events != [] do
      {existing_events, props, registry}
    else
      {event_entries, remaining_props} = split_event_props(props)

      if event_entries == [] do
        {[], remaining_props, registry}
      else
        {bindings, registry} =
          Enum.reduce(event_entries, {[], registry}, fn {prop, kind, value}, {acc, reg} ->
            case register_handler(type, prop, kind, value, props, scope, generation, reg) do
              {:ok, {event_kind, reg_id}, reg} ->
                {[{event_kind, reg_id} | acc], reg}

              :skip ->
                {acc, reg}
            end
          end)

        # Bindings are sorted by event kind for deterministic wire output.
        sorted =
          Enum.sort_by(bindings, fn {kind, reg_id} ->
            {Map.get(protocol_event_kinds(), kind, 255), reg_id}
          end)

        {sorted, remaining_props, registry}
      end
    end
  end

  defp protocol_event_kinds do
    Dala.Ui.Renderer.Protocol.event_kind_to_byte_map()
  end

  defp split_event_props(props) do
    {events_by_kind, remaining} =
      Enum.reduce(props, {%{}, %{}}, fn {key, value}, {events, remaining} ->
        cond do
          key == :target ->
            {events, remaining}

          Map.has_key?(@event_props, key) ->
            if is_nil(value) do
              {events, remaining}
            else
              kind = Map.fetch!(@event_props, key)
              priority = if Map.has_key?(@canonical_event_props, key), do: 0, else: 1

              candidate = {priority, key, kind, value}

              updated =
                case Map.get(events, kind) do
                  nil ->
                    Map.put(events, kind, candidate)

                  {existing_priority, _, _, _} when priority < existing_priority ->
                    Map.put(events, kind, candidate)

                  _existing ->
                    events
                end

              {updated, remaining}
            end

          true ->
            {events, Map.put(remaining, key, value)}
        end
      end)

    events =
      events_by_kind
      |> Map.values()
      |> Enum.map(fn {_priority, key, kind, value} -> {key, kind, value} end)
      |> Enum.sort_by(fn {_key, kind, _value} -> Map.get(protocol_event_kinds(), kind, 255) end)

    {events, remaining}
  end

  defp register_handler(type, prop, kind, value, props, scope, generation, registry) do
    with {:ok, target_pid, tag, event_kind, extra} <-
           parse_handler(value, kind, props, scope) do
      {address, final_kind} =
        build_address(type, prop, tag, event_kind, extra, props, scope, generation)

      reg_id = next_reg_id()

      entry = %{address: address, target_pid: target_pid, kind: final_kind}
      {:ok, {final_kind, reg_id}, Map.put(registry, reg_id, entry)}
    else
      {:error, reason} ->
        Logger.debug(fn ->
          "[Dala.EventRegistry] skipping #{prop} handler: #{inspect(reason)}"
        end)

        :skip
    end
  end

  defp parse_handler({pid, {:list, list_id, :select, index}}, _kind, _props, _scope)
       when is_pid(pid) do
    {:ok, pid, list_id, :select, %{instance: index, widget: :list}}
  end

  defp parse_handler({pid, tag}, kind, _props, _scope) when is_pid(pid) do
    {:ok, pid, tag, kind, %{}}
  end

  defp parse_handler({pid, tag, _opts}, kind, _props, _scope) when is_pid(pid) do
    {:ok, pid, tag, kind, %{}}
  end

  defp parse_handler(pid, kind, props, _scope) when is_pid(pid) do
    {:ok, pid, Map.get(props, :id, kind), kind, %{}}
  end

  defp parse_handler(tag, kind, props, scope) when not is_nil(tag) do
    target = Map.get(props, :target, :screen)

    case Target.resolve(target, %{
           screen_pid: scope.screen_pid,
           component_chain: scope.component_chain
         }) do
      {:ok, pid} -> {:ok, pid, tag, kind, %{}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp parse_handler(nil, _kind, _props, _scope), do: {:error, :nil_handler}

  defp build_address(type, _prop, tag, kind, extra, props, scope, generation) do
    widget = Map.get(extra, :widget, type)
    instance = Map.get(extra, :instance, Map.get(props, :instance))

    id =
      case Address.validate_id(tag) do
        :ok -> tag
        {:error, _} -> fallback_id(props, type, kind)
      end

    address =
      Address.new(
        screen: scope.screen || scope.screen_pid,
        component_path: scope.component_path,
        widget: widget,
        id: id,
        instance: instance,
        render_id: generation
      )

    {address, kind}
  end

  defp fallback_id(props, type, kind) do
    candidate = Map.get(props, :id, type || kind)

    case Address.validate_id(candidate) do
      :ok -> candidate
      {:error, _} -> kind
    end
  end
end

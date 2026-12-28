defmodule Dala.Ui.EventRegistryTest do
  use ExUnit.Case, async: true

  alias Dala.Event.Address
  alias Dala.Ui.EventRegistry

  test "prepares event bindings with monotonic non-reusable reg_ids and strips props" do
    tree = %{
      type: :button,
      props: %{text: "Save", on_tap: :save, on_change: :changed, id: "save"},
      children: []
    }

    {prepared, registry, generation} =
      EventRegistry.prepare_tree(tree, %{screen_pid: self(), screen: MyScreen}, 11)

    assert generation == 11
    refute Map.has_key?(prepared.props, :on_tap)
    refute Map.has_key?(prepared.props, :on_change)
    assert prepared.props.text == "Save"

    assert [{:tap, tap_id}, {:change, change_id}] = prepared.events
    assert tap_id != change_id

    assert %{
             address: %Address{widget: :button, id: :save, render_id: 11},
             target_pid: pid,
             kind: :tap
           } =
             registry[tap_id]

    assert pid == self()

    {_, registry2, _} =
      EventRegistry.prepare_tree(tree, %{screen_pid: self(), screen: MyScreen}, 12)

    assert Map.keys(registry2) |> Enum.all?(fn id -> not Map.has_key?(registry, id) end)
  end

  test "canonical event props win over aliases on the same node" do
    tree = %{
      type: :button,
      props: %{on_press: :alias_tap, on_tap: :real_tap, on_toggle: :toggle},
      children: []
    }

    {prepared, registry, _} =
      EventRegistry.prepare_tree(tree, %{screen_pid: self(), screen: MyScreen})

    assert [{:tap, tap_id}, {:change, change_id}] = prepared.events
    assert registry[tap_id].address.id == :real_tap
    assert registry[change_id].address.id == :toggle
  end

  test "supports explicit pid, target prop, and list row select registrations" do
    target = self()

    tree = %{
      type: :column,
      props: %{},
      children: [
        %{type: :button, props: %{on_tap: {target, :explicit}}, children: []},
        %{type: :button, props: %{on_tap: :via_target, target: target}, children: []},
        %{
          type: :list,
          props: %{on_tap: {target, {:list, :contacts, :select, 7}}},
          children: []
        }
      ]
    }

    {prepared, registry, _} =
      EventRegistry.prepare_tree(tree, %{screen_pid: self(), screen: MyScreen})

    entries = registry |> Map.values() |> Enum.sort_by(& &1.address.id)

    assert Enum.any?(entries, fn e ->
             e.address.id == :explicit and e.address.widget == :button and e.target_pid == target
           end)

    assert Enum.any?(entries, fn e -> e.address.id == :via_target and e.target_pid == target end)

    assert Enum.any?(entries, fn e ->
             e.address.widget == :list and e.address.id == :contacts and e.address.instance == 7 and
               e.kind == :select
           end)

    assert length(prepared.children) == 3
  end

  test "resolve returns error for missing or stale reg ids and counters are monotonic" do
    assert EventRegistry.resolve(%{}, 999) == :error

    {_, registry, _} =
      EventRegistry.prepare_tree(%{type: :text, props: %{on_tap: :x}, children: []}, %{
        screen_pid: self(),
        screen: MyScreen
      })

    [reg_id] = Map.keys(registry)
    assert {:ok, _} = EventRegistry.resolve(registry, reg_id)
    assert reg_id < EventRegistry.next_reg_id()
  end
end

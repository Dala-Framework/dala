defmodule Dala.EventFacadeTest do
  use ExUnit.Case, async: true

  alias Dala.Event
  alias Dala.Event.Address

  test "is_event?/1 matches canonical envelope only" do
    addr = %Address{screen: __MODULE__, widget: :button, id: :save}

    assert Event.is_event?({:dala_event, addr, :tap, %{x: 1}})
    refute Event.is_event?({:tap, :save})
    refute Event.is_event?({:dala_event, %{id: :save}, :tap, nil})
  end

  test "match_address?/2 checks all requested fields" do
    addr = %Address{screen: __MODULE__, widget: :button, id: :save, render_id: 2}

    assert Event.match_address?(addr, widget: :button)
    assert Event.match_address?(addr, widget: :button, id: :save)
    refute Event.match_address?(addr, widget: :button, id: :cancel)
    refute Event.match_address?(addr, render_id: 999)
  end

  test "dispatch/4 sends canonical envelope to pid" do
    addr = %Address{screen: __MODULE__, widget: :button, id: :save}
    assert :ok = Event.dispatch(self(), addr, :tap, %{value: 1})
    assert_receive {:dala_event, ^addr, :tap, %{value: 1}}
  end

  test "send_test/5..7 builds address and dispatches" do
    assert :ok = Event.send_test(self(), __MODULE__, :button, :save, :tap)

    assert_receive {:dala_event, %Address{screen: __MODULE__, widget: :button, id: :save}, :tap,
                    nil}

    assert :ok =
             Event.send_test(self(), __MODULE__, :slider, :volume, :change, %{value: 10},
               render_id: 7
             )

    assert_receive {:dala_event,
                    %Address{screen: __MODULE__, widget: :slider, id: :volume, render_id: 7},
                    :change, %{value: 10}}
  end

  test "emit/5 resolves screen target" do
    addr = %Address{screen: __MODULE__, widget: :button, id: :ok}
    assert :ok = Event.emit(addr, :tap, nil, :screen, %{screen_pid: self(), component_chain: []})
    assert_receive {:dala_event, ^addr, :tap, nil}
  end

  test "emit/5 drops unresolved target without crashing" do
    addr = %Address{screen: __MODULE__, widget: :button, id: :missing}
    assert :ok = Event.emit(addr, :tap, nil, {:pid, :c.pid(0, 999, 0)}, %{})
    refute_receive {:dala_event, _, _, _}
  end
end

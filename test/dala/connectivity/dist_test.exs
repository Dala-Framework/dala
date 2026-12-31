defmodule Dala.Connectivity.DistTest do
  use ExUnit.Case, async: false

  alias Dala.Connectivity.Dist

  setup do
    Dist.clear_status()
    on_exit(fn -> Dist.clear_status() end)
    :ok
  end

  test "resolve_config uses default port 9100 and env overrides" do
    config = Dist.resolve_config(node: :"app@127.0.0.1", env: %{})
    assert config.dist_port == 9100

    config = Dist.resolve_config(node: :"app@127.0.0.1", env: %{"DALA_DIST_PORT" => "9999"})
    assert config.dist_port == 9999

    config =
      Dist.resolve_config(
        node: :"app@127.0.0.1",
        dist_port: 9105,
        env: %{"DALA_DIST_PORT" => "9999"}
      )

    assert config.dist_port == 9105
  end

  test "resolve_config normalizes suffix precedence and trimming" do
    config = Dist.resolve_config(node: :"app@127.0.0.1", env: %{"DALA_NODE_SUFFIX" => "dev1"})
    assert config.node == :"app_dev1@127.0.0.1"

    config =
      Dist.resolve_config(
        node: :"app@127.0.0.1",
        suffix: " abc ",
        env: %{"DALA_NODE_SUFFIX" => "dev1"}
      )

    assert config.node == :"app_abc@127.0.0.1"

    config =
      Dist.resolve_config(
        node: :"app@127.0.0.1",
        suffix: "",
        env: %{"DALA_NODE_SUFFIX" => "dev1"}
      )

    assert config.node == :"app@127.0.0.1"
  end

  test "apply_suffix preserves host and trims" do
    assert Dist.apply_suffix(:"my_app@127.0.0.1", "zy22") == :"my_app_zy22@127.0.0.1"
    assert Dist.apply_suffix(:"my_app@127.0.0.1", nil) == :"my_app@127.0.0.1"
    assert Dist.apply_suffix(:"my_app@127.0.0.1", "  ") == :"my_app@127.0.0.1"
  end

  test "release_mode? reads env map" do
    assert Dist.release_mode?(%{"DALA_RELEASE" => "1"})
    refute Dist.release_mode?(%{"DALA_RELEASE" => "0"})
    refute Dist.release_mode?(%{})
  end

  test "ensure_started is disabled in release mode" do
    assert :ok =
             Dist.ensure_started(
               platform: :android,
               node: :"app@127.0.0.1",
               cookie: :secret,
               env: %{"DALA_RELEASE" => "1"}
             )

    assert %{state: :disabled, reason: :release_mode, dist_port: 9100} = Dist.status()
  end

  test "ensure_started records iOS boot-started status" do
    assert :ok =
             Dist.ensure_started(
               platform: :ios,
               node: :"app_ios@127.0.0.1",
               cookie: :secret,
               dist_port: 9100,
               env: %{}
             )

    assert %{state: :started, platform: :ios, reason: :boot_started, dist_port: 9100} =
             Dist.status()
  end

  test "ensure_started android reports started when epmd is reachable" do
    parent = self()

    assert :ok =
             Dist.ensure_started(
               platform: :android,
               node: :"app@127.0.0.1",
               cookie: :secret,
               env: %{},
               delay: 0,
               epmd_timeout: 50,
               epmd_poll: 1,
               epmd_connect: fn -> :ready end,
               sleep: fn _ -> :ok end,
               node_start: fn node ->
                 send(parent, {:node_start, node})
                 {:ok, self()}
               end,
               node_set_cookie: fn cookie ->
                 send(parent, {:cookie, cookie})
                 true
               end
             )

    assert_receive {:node_start, :"app@127.0.0.1"}
    assert_receive {:cookie, :secret}

    wait_until(fn -> Dist.status().state == :started end)

    assert %{state: :started, platform: :android, node: :"app@127.0.0.1", dist_port: 9100} =
             Dist.status()
  end

  test "ensure_started android reports skipped timeout when epmd is unreachable" do
    assert :ok =
             Dist.ensure_started(
               platform: :android,
               node: :"app@127.0.0.1",
               cookie: :secret,
               env: %{},
               delay: 0,
               epmd_timeout: 5,
               epmd_poll: 1,
               epmd_connect: fn -> :not_ready end,
               sleep: fn _ -> :ok end,
               node_start: fn _ -> flunk("node_start must not run on epmd timeout") end
             )

    wait_until(fn -> Dist.status().state == :skipped end)

    assert %{state: :skipped, reason: :epmd_timeout, platform: :android, node: :"app@127.0.0.1"} =
             Dist.status()

    assert Dist.status().message =~ "EPMD not reachable"
  end

  test "ensure_started android reports failed node start" do
    assert :ok =
             Dist.ensure_started(
               platform: :android,
               node: :"app@127.0.0.1",
               cookie: :secret,
               env: %{},
               delay: 0,
               epmd_timeout: 10,
               epmd_poll: 1,
               epmd_connect: fn -> :ready end,
               sleep: fn _ -> :ok end,
               node_start: fn _ -> {:error, :nodistribution} end,
               node_set_cookie: fn _ -> flunk("cookie must not be set on failure") end
             )

    wait_until(fn -> Dist.status().state == :failed end)
    assert %{state: :failed, reason: :nodistribution} = Dist.status()
  end

  test "classify_start_result handles common outcomes" do
    assert {:ok, :started} = Dist.classify_start_result({:ok, self()})

    assert {:ok, :already_started} =
             Dist.classify_start_result({:error, {:already_started, self()}})

    assert {:error, :nodistribution, _} = Dist.classify_start_result({:error, :nodistribution})
    assert {:error, :start_failed, _} = Dist.classify_start_result({:error, :badarg})
  end

  defp wait_until(fun, attempts \\ 50)

  defp wait_until(_fun, attempts) when attempts <= 0 do
    refute true, "condition not met, status=#{inspect(Dist.status())}"
  end

  defp wait_until(fun, attempts) do
    if fun.() do
      :ok
    else
      Process.sleep(10)
      wait_until(fun, attempts - 1)
    end
  end
end

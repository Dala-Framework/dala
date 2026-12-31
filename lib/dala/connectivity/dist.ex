defmodule Dala.Dist do
  @moduledoc """
  Convenience shorthand for `Dala.Connectivity.Dist`.

  All functions are delegated to `Dala.Connectivity.Dist`.
  """

  defdelegate cookie_from_env(env_var, app_name), to: Dala.Connectivity.Dist
  defdelegate ensure_started(opts), to: Dala.Connectivity.Dist
  defdelegate status(), to: Dala.Connectivity.Dist
  defdelegate stop(), to: Dala.Connectivity.Dist

  @doc false
  defdelegate release_mode?(), to: Dala.Connectivity.Dist

  @doc false
  defdelegate apply_suffix(base_node, suffix), to: Dala.Connectivity.Dist
end

defmodule Dala.Connectivity.Dist do
  @compile {:nowarn_undefined, [:Nx]}
  @moduledoc """
  Platform-aware Erlang distribution startup.

  On iOS, distribution is started at BEAM launch via native boot args
  (`-name`/`-setcookie`/`-kernel inet_dist_listen_*`), so `ensure_started/1`
  only records status.

  On Android, starting distribution at BEAM launch races with Android's hwui
  thread pool initialization (~125ms window), corrupting an internal mutex and
  causing a SIGABRT. The fix is to defer `Node.start/2` until after the UI has
  fully settled.

  Additionally, `mix dala.connect` runs `adb reverse tcp:4369 tcp:4369` to tunnel
  Mac EPMD into the device. OTP's `Node.start/2` would ordinarily spawn a local
  `epmd` daemon that also tries to bind port 4369 — causing a port conflict and
  crash. The fix: set `start_epmd: false` and wait for the ADB-tunnelled EPMD to
  be reachable before calling `Node.start/2`. If the tunnel is not up within the
  configured timeout (standalone launch, no `mix dala.connect`), distribution is
  skipped gracefully.

  ## Usage (in your app's start/0)

      # ⚠️ NEVER use hardcoded cookies in production!
      # Generate a secure cookie per app and store it securely.
      cookie = Dala.Dist.cookie_from_env("MY_APP_DIST_COOKIE", "my_app")
      Dala.Dist.ensure_started(node: :"my_app@127.0.0.1", cookie: cookie)
      Dala.Dist.status()

  Options:
  - `:node`         — base node name atom (required on Android)
  - `:cookie`       — cookie atom (required on Android) — use `cookie_from_env/2`
  - `:delay`        — ms to wait before starting dist on Android (default: `3000`)
  - `:dist_port`    — Erlang dist listen port (default: `9100`)
  - `:epmd_timeout` — ms to wait for EPMD tunnel readiness (default: `10000`)
  - `:epmd_poll`    — ms between EPMD readiness probes (default: `500`)
  - `:suffix`       — explicit node suffix (overrides `DALA_NODE_SUFFIX` env)

  Environment variables:
  - `DALA_RELEASE=1` disables remote debug distribution.
  - `DALA_NODE_SUFFIX` / `dala_NODE_SUFFIX` appends a device suffix to the node name.
  - `DALA_DIST_PORT` provides the default dist port when `:dist_port` is not passed.
  - `DALA_EPMD_TIMEOUT_MS` / `DALA_EPMD_POLL_MS` tune Android EPMD tunnel waiting.
  """

  @default_delay 3_000
  @default_dist_port 9100
  @default_epmd_timeout 10_000
  @default_epmd_poll 500
  @status_key {__MODULE__, :status}

  @type state :: :disabled | :starting | :waiting_for_epmd | :started | :skipped | :failed

  @type status :: %{
          state: state(),
          platform: atom() | nil,
          node: node() | nil,
          dist_port: pos_integer() | nil,
          reason: atom() | nil,
          message: String.t() | nil
        }

  @doc """
  Returns the current distribution startup status.

  The status is observational/debug state. It is updated by `ensure_started/1`
  and the Android deferred startup worker.
  """
  @spec status() :: status()
  def status do
    :persistent_term.get(@status_key, default_status())
  end

  @doc false
  @spec put_status(map()) :: status()
  def put_status(attrs) when is_map(attrs) do
    status = Map.merge(default_status(), attrs)
    :persistent_term.put(@status_key, status)
    status
  end

  @doc false
  @spec clear_status() :: :ok
  def clear_status do
    :persistent_term.erase(@status_key)
    :ok
  end

  @doc """
  Generate a secure distribution cookie from environment or derive from app name.

  Looks up `env_var` first; if not set, derives a deterministic cookie from
  the `app_name` string using a hash. The derived cookie is *not* cryptographically
  random — it just avoids the worst practice of hardcoded atoms like `:secret`.

  For production, **always set the environment variable** to a strong random value:

      # Generate with: openssl rand -hex 32
      MY_APP_DIST_COOKIE=9f3a... mix dala.deploy

  Examples:

      # From env (recommended):
      cookie = Dala.Dist.cookie_from_env("MY_APP_DIST_COOKIE", "my_app")

      # Fallback (development only):
      cookie = Dala.Dist.cookie_from_env("MY_APP_DIST_COOKIE", :my_app)

  """
  @spec cookie_from_env(String.t(), atom() | String.t()) :: atom()
  def cookie_from_env(env_var, app_name) when is_atom(app_name) do
    cookie_from_env(env_var, Atom.to_string(app_name))
  end

  def cookie_from_env(env_var, app_name) when is_binary(app_name) do
    case System.get_env(env_var) do
      nil ->
        # Development fallback: derive from app name
        log("Dala.Dist: no " <> env_var <> " set, deriving cookie from app name")
        :erlang.md5(app_name) |> Base.encode16() |> String.to_atom()

      cookie_str ->
        # Validate cookie format to prevent issues
        if String.length(cookie_str) == 0 or String.length(cookie_str) > 255 do
          log("Dala.Dist: invalid cookie length in " <> env_var <> ", using fallback")
          :erlang.md5(app_name) |> Base.encode16() |> String.to_atom()
        else
          # Log warning about atom creation (atoms are not GC'd)
          log(
            "Dala.Dist: using cookie from " <>
              env_var <> " (atoms are not garbage collected)"
          )

          String.to_atom(cookie_str)
        end
    end
  end

  @doc """
  Ensure Erlang distribution is running for the current platform.

  - iOS: no-op at runtime (dist is already started via BEAM boot args).
  - Android: spawns a process that sleeps for `:delay` ms then waits for
    the adb-tunnelled EPMD endpoint, starts distribution with
    `start_epmd: false`, and pins the dist port.

  Returns `:ok` for backward compatibility. Use `status/0` for the resolved
  node/port and startup outcome.

  Options:
  - `:node`         — base node name atom (required on Android)
  - `:cookie`       — cookie atom (required on Android)
  - `:delay`        — ms to wait before starting dist (default: `3000`)
  - `:dist_port`    — Erlang dist listen port (default: `9100`)
  - `:epmd_timeout` — ms to wait for EPMD tunnel readiness (default: `10000`)
  - `:epmd_poll`    — ms between EPMD readiness probes (default: `500`)
  - `:suffix`       — explicit node suffix (overrides env)
  """
  @spec ensure_started(keyword()) :: :ok
  def ensure_started(opts \\ []) do
    config = resolve_config(opts)

    cond do
      config.release_mode ->
        put_status(%{
          state: :disabled,
          platform: config.platform,
          node: nil,
          dist_port: config.dist_port,
          reason: :release_mode,
          message: "remote debug distribution disabled in release mode"
        })

        :ok

      true ->
        case config.platform do
          :ios ->
            put_status(%{
              state: :started,
              platform: :ios,
              node: config.node,
              dist_port: config.dist_port,
              reason: :boot_started,
              message: "distribution is started by iOS boot args"
            })

            :ok

          :android ->
            ensure_started_android(config)

          other ->
            put_status(%{
              state: :skipped,
              platform: other,
              node: config.node,
              dist_port: config.dist_port,
              reason: :unsupported_platform,
              message: "distribution startup not supported on platform #{inspect(other)}"
            })

            :ok
        end
    end
  end

  defp ensure_started_android(config) do
    unless is_atom(config.base_node) and not is_nil(config.base_node) do
      raise ArgumentError, "Dala.Dist.ensure_started/1 requires :node on Android"
    end

    unless is_atom(config.cookie) and not is_nil(config.cookie) do
      raise ArgumentError, "Dala.Dist.ensure_started/1 requires :cookie on Android"
    end

    if config.node != config.base_node do
      log("Dala.Dist: node suffix applied — #{config.base_node} → #{config.node}")
    end

    put_status(%{
      state: :starting,
      platform: :android,
      node: config.node,
      dist_port: config.dist_port,
      reason: :deferred,
      message: "deferring Android distribution startup"
    })

    starter = Keyword.get(config.opts, :starter, &spawn/1)
    starter.(fn -> start_after(config) end)
    :ok
  end

  @doc false
  @spec resolve_config(keyword()) :: map()
  def resolve_config(opts \\ []) when is_list(opts) do
    env = Keyword.get(opts, :env, System.get_env())
    platform = Keyword.get(opts, :platform, safe_platform())
    dist_port = resolve_dist_port(opts, env)
    base_node = Keyword.get(opts, :node)
    suffix = resolve_suffix(opts, env)
    node = if is_atom(base_node), do: apply_suffix(base_node, suffix), else: base_node

    %{
      opts: opts,
      env: env,
      platform: platform,
      release_mode: release_mode?(env),
      base_node: base_node,
      node: node,
      suffix: suffix,
      cookie: Keyword.get(opts, :cookie),
      dist_port: dist_port,
      delay: resolve_non_neg_integer(Keyword.get(opts, :delay), @default_delay),
      epmd_timeout:
        resolve_non_neg_integer(
          Keyword.get(opts, :epmd_timeout, env_int(env, "DALA_EPMD_TIMEOUT_MS")),
          @default_epmd_timeout
        ),
      epmd_poll:
        resolve_pos_integer(
          Keyword.get(opts, :epmd_poll, env_int(env, "DALA_EPMD_POLL_MS")),
          @default_epmd_poll
        )
    }
  end

  defp resolve_suffix(opts, env) do
    case Keyword.fetch(opts, :suffix) do
      {:ok, suffix} ->
        normalize_suffix(suffix)

      :error ->
        normalize_suffix(env_value(env, "DALA_NODE_SUFFIX") || env_value(env, "dala_NODE_SUFFIX"))
    end
  end

  defp resolve_dist_port(opts, env) do
    case Keyword.fetch(opts, :dist_port) do
      {:ok, value} -> resolve_pos_integer(value, @default_dist_port)
      :error -> resolve_pos_integer(env_int(env, "DALA_DIST_PORT"), @default_dist_port)
    end
  end

  defp normalize_suffix(nil), do: nil
  defp normalize_suffix(""), do: nil

  defp normalize_suffix(suffix) when is_binary(suffix) do
    suffix = String.trim(suffix)
    if suffix == "", do: nil, else: suffix
  end

  defp normalize_suffix(suffix) when is_atom(suffix),
    do: suffix |> Atom.to_string() |> normalize_suffix()

  defp normalize_suffix(_), do: nil

  defp resolve_non_neg_integer(value, _default) when is_integer(value) and value >= 0, do: value

  defp resolve_non_neg_integer(value, default) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {parsed, ""} when parsed >= 0 -> parsed
      _ -> default
    end
  end

  defp resolve_non_neg_integer(_value, default), do: default

  defp resolve_pos_integer(value, _default) when is_integer(value) and value > 0, do: value

  defp resolve_pos_integer(value, default) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {parsed, ""} when parsed > 0 -> parsed
      _ -> default
    end
  end

  defp resolve_pos_integer(_value, default), do: default

  defp env_int(env, key) do
    case env_value(env, key) do
      nil -> nil
      value -> value
    end
  end

  defp env_value(env, key) when is_map(env),
    do: Map.get(env, key) || Map.get(env, String.to_atom(key))

  defp env_value(_env, key), do: System.get_env(key)

  @doc false
  @spec release_mode?() :: boolean()
  def release_mode?, do: release_mode?(System.get_env())

  @doc false
  @spec release_mode?(map() | keyword()) :: boolean()
  def release_mode?(env) when is_map(env) do
    env_value(env, "DALA_RELEASE") == "1"
  end

  def release_mode?(env) when is_list(env) do
    env |> Map.new() |> release_mode?()
  end

  @doc false
  @spec apply_suffix(node(), String.t() | nil) :: node()
  def apply_suffix(base_node, nil), do: base_node
  def apply_suffix(base_node, ""), do: base_node

  def apply_suffix(base_node, suffix) when is_binary(suffix) do
    suffix = String.trim(suffix)

    if suffix == "" do
      base_node
    else
      case String.split(Atom.to_string(base_node), "@", parts: 2) do
        [name, host] -> :"#{name}_#{suffix}@#{host}"
        [name] -> :"#{name}_#{suffix}"
      end
    end
  end

  def apply_suffix(base_node, suffix) when is_atom(suffix) do
    apply_suffix(base_node, Atom.to_string(suffix))
  end

  @doc """
  Stop Erlang distribution and shut down EPMD.

  Disconnects all connected nodes, stops the distribution listener, and
  terminates the local EPMD daemon if one was started by this node.

  Intended for use after an OTA update session or when forming a `Dala.Cluster`
  connection that should not persist. The app continues running normally after
  calling `stop/0` — only remote connectivity is removed.

  Returns `:ok` whether or not distribution was running.
  """
  @spec stop() :: :ok
  def stop do
    if Node.alive?() do
      Enum.each(Node.list(), &Node.disconnect/1)
      :net_kernel.stop()
    end

    :ok
  end

  defp start_after(config) do
    sleep(config, config.delay)

    log(
      "Dala.Dist: waiting for EPMD on 127.0.0.1:4369 (timeout=#{config.epmd_timeout}ms poll=#{config.epmd_poll}ms node=#{inspect(config.node)} port=#{config.dist_port})"
    )

    put_status(%{
      state: :waiting_for_epmd,
      platform: :android,
      node: config.node,
      dist_port: config.dist_port,
      reason: :waiting_for_epmd,
      message: "waiting for adb-reverse EPMD tunnel on 127.0.0.1:4369"
    })

    case wait_for_epmd(config) do
      :ready ->
        log("Dala.Dist: EPMD reachable, starting dist")
        start_distribution(config)

      :timeout ->
        log(
          "Dala.Dist: no EPMD on port 4369 after #{config.epmd_timeout}ms -- skipping dist (run mix dala.connect to enable)"
        )

        put_status(%{
          state: :skipped,
          platform: :android,
          node: config.node,
          dist_port: config.dist_port,
          reason: :epmd_timeout,
          message:
            "EPMD not reachable on 127.0.0.1:4369 after #{config.epmd_timeout}ms; run mix dala.connect to enable remote debug"
        })

        :ok
    end
  end

  defp start_distribution(config) do
    # OTP auth tries to write HOME/.config/erlang/.erlang.cookie — ensure the dir exists.
    home =
      env_value(config.env, "HOME") || System.get_env("HOME") || "/data/data/com.dala.demo/files"

    File.mkdir_p("#{home}/.config/erlang")

    # Prevent OTP from spawning a local epmd daemon — the Mac's EPMD is available
    # via the ADB reverse tunnel and we must not fight it for port 4369.
    :application.set_env(:kernel, :start_epmd, false)
    # Pin the dist port so dev_connect.sh knows which port to adb-forward.
    :application.set_env(:kernel, :inet_dist_listen_min, config.dist_port)
    :application.set_env(:kernel, :inet_dist_listen_max, config.dist_port)

    result = node_start(config)

    log(
      "Dala.Dist: result=#{inspect(result)} node=#{inspect(config.node)} port=#{config.dist_port}"
    )

    case classify_start_result(result) do
      {:ok, reason} ->
        node_set_cookie(config)

        put_status(%{
          state: :started,
          platform: :android,
          node: config.node,
          dist_port: config.dist_port,
          reason: reason,
          message: "Erlang distribution started"
        })

        log(
          "Dala.Dist: distribution started node=#{inspect(config.node)} port=#{config.dist_port}"
        )

      {:error, reason, message} ->
        put_status(%{
          state: :failed,
          platform: :android,
          node: config.node,
          dist_port: config.dist_port,
          reason: reason,
          message: message
        })

        log(
          "Dala.Dist: distribution start failed reason=#{inspect(reason)} detail=#{inspect(result)}"
        )
    end

    :ok
  end

  @doc false
  @spec classify_start_result(term()) :: {:ok, atom()} | {:error, atom(), String.t()}
  def classify_start_result({:ok, _pid}), do: {:ok, :started}
  def classify_start_result({:error, {:already_started, _pid}}), do: {:ok, :already_started}
  def classify_start_result({:error, {{:already_started, _pid}, _}}), do: {:ok, :already_started}

  def classify_start_result({:error, :nodistribution}),
    do: {:error, :nodistribution, "Node.start returned :nodistribution"}

  def classify_start_result({:error, reason}),
    do: {:error, :start_failed, "Node.start failed: #{inspect(reason)}"}

  def classify_start_result(other),
    do: {:error, :start_failed, "Node.start returned unexpected result: #{inspect(other)}"}

  defp node_start(config) do
    starter = Keyword.get(config.opts, :node_start, fn node -> Node.start(node, :longnames) end)
    starter.(config.node)
  end

  defp node_set_cookie(config) do
    setter = Keyword.get(config.opts, :node_set_cookie, fn cookie -> Node.set_cookie(cookie) end)
    setter.(config.cookie)
  end

  # Poll port 4369 until the ADB-tunnelled Mac EPMD responds or we time out.
  defp wait_for_epmd(config) do
    timeout = config.epmd_timeout
    poll = config.epmd_poll
    connect = Keyword.get(config.opts, :epmd_connect, &default_epmd_connect/0)
    started = System.monotonic_time(:millisecond)
    do_wait_for_epmd(connect, started, timeout, poll, config)
  end

  defp do_wait_for_epmd(connect, started, timeout, poll, config) do
    if System.monotonic_time(:millisecond) - started >= timeout do
      :timeout
    else
      case connect.() do
        :ready ->
          :ready

        _ ->
          sleep(config, poll)
          do_wait_for_epmd(connect, started, timeout, poll, config)
      end
    end
  end

  defp default_epmd_connect do
    case :gen_tcp.connect({127, 0, 0, 1}, 4369, [], 200) do
      {:ok, sock} ->
        :gen_tcp.close(sock)
        :ready

      {:error, _} ->
        :not_ready
    end
  end

  defp sleep(config, ms) do
    sleeper = Keyword.get(config.opts, :sleep, &Process.sleep/1)
    sleeper.(ms)
  end

  defp safe_platform do
    Dala.Platform.Native.platform()
  rescue
    _ -> :unknown
  catch
    _, _ -> :unknown
  end

  defp log(message) do
    Dala.Platform.Native.log(message)
  rescue
    _ -> :ok
  catch
    _, _ -> :ok
  end

  defp default_status do
    %{state: :unknown, platform: nil, node: nil, dist_port: nil, reason: nil, message: nil}
  end
end

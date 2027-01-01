defmodule Dala.Platform.Background do
  @moduledoc """
  Platform-sanctioned background execution leases.

  Dala does not keep an app alive by playing silent audio. Instead it requests
  the operating system's supported mechanism and returns a lease describing
  what was actually granted:

    * `:finite_task` on iOS — a bounded `UIApplication` background task. The
      lease expires when the OS revokes the task allowance; callers receive
      `{:background, :expired, lease_id}` and should checkpoint and stop work.
    * `:foreground_service` on Android — an app-declared foreground service
      with an ongoing notification. The service stays active until the last
      lease is released; asynchronous failures arrive as
      `{:background, :failed, lease_id, reason}`.

  ## Examples

      case Dala.Platform.Background.acquire(
             name: "upload",
             notification: %{title: "Uploading", body: "Syncing photos"}
           ) do
        {:ok, %{id: lease_id, mode: :finite_task}} ->
          # handle {:background, :expired, lease_id} in handle_info/2
          lease_id

        {:ok, %{id: lease_id, mode: :foreground_service}} ->
          lease_id

        {:error, reason} ->
          # :unsupported | :not_configured | :permission_denied |
          # :unavailable | :invalid_request
          reason
      end

      Dala.Platform.Background.release(lease_id)

  `release/2` is idempotent: releasing an expired, already-released, or unknown
  lease id returns `:ok`.

  ## Events

  The process that called `acquire/2` receives:

      {:background, :expired, lease_id}
      {:background, :failed, lease_id, reason}

  Genuine background audio, location, or other platform background modes remain
  app-owned: declare and operate those APIs yourself. `acquire/2` never adds
  `UIBackgroundModes` or starts an audio session.

  ## Migration from `keep_alive/0,1` and `stop/0,1`

  Replace:

      Dala.Platform.Background.keep_alive()
      Dala.Platform.Background.stop()

  with `acquire/2` (store the returned lease id and handle expiration events)
  and `release/2`. The old functions were removed because indefinite iOS
  keep-alive via a silent audio session is not a supported platform mechanism.
  """

  @type mode :: :finite_task | :foreground_service
  @type lease :: %{id: non_neg_integer(), mode: mode()}
  @type error_reason ::
          :invalid_request | :unsupported | :not_configured | :permission_denied | :unavailable
  @type notification :: %{title: binary(), body: binary()}
  @type acquire_opts :: [name: binary(), notification: notification()]

  @modes [:finite_task, :foreground_service]
  @error_reasons [
    :invalid_request,
    :unsupported,
    :not_configured,
    :permission_denied,
    :unavailable
  ]
  @default_name "Dala background task"

  @doc """
  Request a background execution lease.

  Options:

    * `:name` — binary task label passed to iOS (default `"Dala background task"`).
    * `:notification` — map with binary `:title` and `:body` for the Android
      foreground-service notification. The service uses app defaults when omitted.
  """
  @spec acquire() :: {:ok, lease()} | {:error, error_reason()}
  @spec acquire(acquire_opts() | module()) :: {:ok, lease()} | {:error, error_reason()}
  @spec acquire(acquire_opts(), module()) :: {:ok, lease()} | {:error, error_reason()}
  def acquire(), do: acquire([], default_native())
  def acquire(native) when is_atom(native) and not is_nil(native), do: acquire([], native)
  def acquire(opts) when is_list(opts), do: acquire(opts, default_native())

  def acquire(opts, native) do
    with {:ok, name, title, body} <- normalize_opts(opts) do
      invoke(native, fn -> native.background_acquire(name, title, body, self()) end)
      |> normalize_acquire_result()
    end
  end

  @doc """
  Release a background execution lease.

  Returns `:ok` for an active lease and is idempotent for expired,
  already-released, or unknown lease ids. Invalid input returns
  `{:error, :invalid_request}`.
  """
  @spec release(non_neg_integer()) :: :ok | {:error, error_reason()}
  @spec release(non_neg_integer(), module()) :: :ok | {:error, error_reason()}
  def release(lease_id, native \\ default_native())

  def release(lease_id, native) when is_integer(lease_id) and lease_id >= 0 do
    invoke(native, fn -> native.background_release(lease_id) end)
  end

  def release(_lease_id, _native), do: {:error, :invalid_request}

  defp normalize_opts(opts) when is_list(opts) do
    with true <- Keyword.keyword?(opts),
         {:ok, validated} <- Keyword.validate(opts, [:name, :notification]),
         {:ok, name} <- validate_name(Keyword.get(validated, :name, @default_name)),
         {:ok, title, body} <- validate_notification(Keyword.get(validated, :notification)) do
      {:ok, name, title, body}
    else
      _ -> {:error, :invalid_request}
    end
  end

  defp normalize_opts(_), do: {:error, :invalid_request}

  defp validate_name(name) when is_binary(name) and byte_size(name) > 0, do: {:ok, name}
  defp validate_name(_), do: {:error, :invalid_request}

  defp validate_notification(nil), do: {:ok, "", ""}

  defp validate_notification(%{title: title, body: body})
       when is_binary(title) and is_binary(body),
       do: {:ok, title, body}

  defp validate_notification(_), do: {:error, :invalid_request}

  defp normalize_acquire_result({:ok, id, mode})
       when is_integer(id) and id >= 0 and mode in @modes,
       do: {:ok, %{id: id, mode: mode}}

  defp normalize_acquire_result({:ok, %{id: id, mode: mode}})
       when is_integer(id) and id >= 0 and mode in @modes,
       do: {:ok, %{id: id, mode: mode}}

  defp normalize_acquire_result({:error, reason}) when reason in @error_reasons,
    do: {:error, reason}

  defp normalize_acquire_result({:error, _reason}), do: {:error, :unavailable}
  defp normalize_acquire_result(_), do: {:error, :unavailable}

  defp invoke(native, fun) do
    fun.()
  rescue
    error ->
      case error do
        %ErlangError{original: :nif_not_loaded} ->
          {:error, :unsupported}

        %UndefinedFunctionError{module: ^native, function: function}
        when function in [:background_acquire, :background_release] ->
          {:error, :unsupported}

        _ ->
          reraise error, __STACKTRACE__
      end
  end

  defp default_native, do: Application.get_env(:dala, :native_module, Dala.Platform.Native)
end

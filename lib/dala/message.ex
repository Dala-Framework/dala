defmodule Dala.Message do
  @moduledoc """
  Canonical, versioned envelope for messages exchanged between Dala processes.

  A message is carried in the mailbox as `{:dala_message, %Dala.Message{}}` so
  it cannot be confused with arbitrary process terms. It identifies the
  sender (`source`), the communication channel/topic (`channel`), the event
  name (`event`), an opaque `payload`, and optional `meta` data.

  ## Building and validating

      {:ok, msg} =
        Dala.Message.new(
          kind: :dispatch,
          source: [kind: :service, id: MyApp.Worker],
          channel: {:worker, :sync},
          event: :start,
          payload: %{id: 42}
        )

      {:error, reason} =
        Dala.Message.new(kind: :dispatch, channel: {:worker, :sync}, event: :start)

  Validation never converts runtime strings to atoms. Missing or malformed
  fields return `{:error, reason}` from `new/1` and prevent delivery.

  ## Matching

      Dala.Message.match?(msg, kind: :dispatch, event: :start)
      Dala.Message.match?({:dala_message, msg}, channel: {:worker, :sync})

  ## UI event interoperability

  Existing `{:dala_event, %Dala.Event.Address{}, event, payload}` envelopes
  convert losslessly with `from_event/2` and `to_event/1`.
  """

  alias Dala.Event.Address
  alias Dala.Message.Source

  import Kernel, except: [send: 2]
  require Logger

  @version 1
  @kinds [:ui_event, :device, :platform, :pubsub, :dispatch, :internal]

  @type kind :: :ui_event | :device | :platform | :pubsub | :dispatch | :internal
  @type channel :: binary() | {namespace :: atom(), key :: term()}

  @type target ::
          pid()
          | atom()
          | {:via, module(), term()}
          | {:screen, pid() | atom() | integer()}

  @type t :: %__MODULE__{
          version: pos_integer(),
          kind: kind(),
          source: Source.t(),
          channel: channel(),
          event: atom(),
          payload: term(),
          meta: map()
        }

  @enforce_keys [:kind, :source, :channel, :event]
  defstruct version: @version,
            kind: nil,
            source: nil,
            channel: nil,
            event: nil,
            payload: nil,
            meta: %{}

  @doc "Return the supported contract version."
  @spec version() :: pos_integer()
  def version, do: @version

  @doc "Return the supported message kinds."
  @spec kinds() :: [kind()]
  def kinds, do: @kinds

  @doc """
  Build and validate a message from a keyword list or map.

  Required fields are `:kind`, `:source`, `:channel`, and `:event`. Optional
  fields are `:version` (default `1`), `:payload` (default `nil`), and `:meta`
  (default `%{}`).
  """
  @spec new(keyword() | map()) :: {:ok, t()} | {:error, term()}
  def new(attrs) when is_list(attrs) or is_map(attrs) do
    attrs = Map.new(attrs)

    with {:ok, source} <- normalize_source(Map.get(attrs, :source)),
         :ok <- validate_version(Map.get(attrs, :version, @version)),
         kind = Map.get(attrs, :kind),
         :ok <- validate_kind(kind),
         channel = Map.get(attrs, :channel),
         :ok <- validate_topic(channel),
         event = Map.get(attrs, :event),
         :ok <- validate_event(event),
         meta = Map.get(attrs, :meta, %{}),
         :ok <- validate_meta(meta) do
      {:ok,
       %__MODULE__{
         version: Map.get(attrs, :version, @version),
         kind: kind,
         source: source,
         channel: channel,
         event: event,
         payload: Map.get(attrs, :payload),
         meta: meta
       }}
    end
  end

  def new(_), do: {:error, :invalid_message}

  @doc "Build a message or raise `ArgumentError` on invalid input."
  @spec new!(keyword() | map()) :: t()
  def new!(attrs) do
    case new(attrs) do
      {:ok, message} -> message
      {:error, reason} -> raise ArgumentError, "invalid Dala.Message: #{inspect(reason)}"
    end
  end

  @doc "Validate a message struct."
  @spec validate(t()) :: :ok | {:error, term()}
  def validate(%__MODULE__{} = message) do
    with :ok <- validate_version(message.version),
         :ok <- validate_kind(message.kind),
         :ok <- validate_source(message.source),
         :ok <- validate_topic(message.channel),
         :ok <- validate_event(message.event),
         :ok <- validate_meta(message.meta) do
      :ok
    end
  end

  def validate(_), do: {:error, :invalid_message}

  @doc "True when the term is a valid `%Dala.Message{}`."
  @spec valid?(term()) :: boolean()
  def valid?(%__MODULE__{} = message), do: validate(message) == :ok
  def valid?(_), do: false

  @doc """
  Wrap a message (or an existing envelope) as `{:dala_message, message}`.

  Returns `{:error, reason}` for invalid messages so callers can avoid
  delivering malformed envelopes.
  """
  @spec wrap(t() | {:dala_message, t()}) :: {:ok, {:dala_message, t()}} | {:error, term()}
  def wrap(%__MODULE__{} = message) do
    case validate(message) do
      :ok -> {:ok, {:dala_message, message}}
      {:error, reason} -> {:error, reason}
    end
  end

  def wrap({:dala_message, %__MODULE__{} = message}), do: wrap(message)
  def wrap(_), do: {:error, :invalid_message}

  @doc "Extract a validated `%Dala.Message{}` from a message struct or envelope."
  @spec unwrap(term()) :: {:ok, t()} | {:error, term()}
  def unwrap(%__MODULE__{} = message) do
    case validate(message) do
      :ok -> {:ok, message}
      {:error, reason} -> {:error, reason}
    end
  end

  def unwrap({:dala_message, %__MODULE__{} = message}), do: unwrap(message)
  def unwrap(_), do: {:error, :not_a_message}

  @doc "True when the term is a valid mailbox envelope `{:dala_message, %Dala.Message{}}`."
  @spec envelope?(term()) :: boolean()
  def envelope?({:dala_message, %__MODULE__{} = message}), do: validate(message) == :ok
  def envelope?(_), do: false

  @doc """
  Validate a topic/channel.

  Legacy binary topics are accepted unchanged. Typed topics are
  `{namespace, key}` tuples with an atom namespace and an id-like key (no
  pids, refs, or functions).
  """
  @spec validate_topic(term()) :: :ok | {:error, term()}
  def validate_topic(topic) when is_binary(topic), do: :ok

  def validate_topic({namespace, key}) when is_atom(namespace) and not is_nil(namespace) do
    case Address.validate_id(key) do
      :ok -> :ok
      {:error, reason} -> {:error, {:invalid_topic, reason}}
    end
  end

  def validate_topic(_), do: {:error, :invalid_topic}

  @doc "Build a validated typed topic `{namespace, key}`."
  @spec topic(atom(), term()) :: {:ok, {atom(), term()}} | {:error, term()}
  def topic(namespace, key) do
    topic = {namespace, key}

    case validate_topic(topic) do
      :ok -> {:ok, topic}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Match a message or envelope against field filters.

  Supported fields: `:kind`, `:source` (a source struct, map, or keyword list
  matched field-by-field), `:channel`, `:event`, `:payload`, `:meta`, and
  `:version`. Non-message terms never match.
  """
  @spec match?(term(), keyword()) :: boolean()
  def match?(term, filters) when is_list(filters) do
    case unwrap(term) do
      {:ok, message} -> Enum.all?(filters, &match_filter?(message, &1))
      {:error, _} -> false
    end
  end

  def match?(_, _), do: false

  @doc "Convert a message or envelope to a plain map."
  @spec to_map(term()) :: map() | {:error, term()}
  def to_map(%__MODULE__{} = message) do
    %{
      version: message.version,
      kind: message.kind,
      source: source_to_map(message.source),
      channel: message.channel,
      event: message.event,
      payload: message.payload,
      meta: message.meta
    }
  end

  def to_map({:dala_message, %__MODULE__{} = message}), do: to_map(message)
  def to_map(_), do: {:error, :not_a_message}

  @doc "Format a message as a short human-readable string."
  @spec format(term()) :: String.t()
  def format(%__MODULE__{} = message) do
    "Dala.Message<#{message.kind} #{format_source(message.source)} -> " <>
      "#{format_channel(message.channel)}##{format_atom(message.event)}>"
  end

  def format({:dala_message, %__MODULE__{} = message}), do: format(message)
  def format(other), do: inspect(other)

  @doc """
  Dispatch a contract message to a resolved target.

  Targets accept a pid, a registered process name, a `{:via, mod, key}`
  tuple, or `{:screen, identifier}` (resolved through
  `Dala.Screen.Manager`). The message may be a `%Dala.Message{}`, a
  `{:dala_message, _}` envelope, or attributes accepted by `new/1`. Returns
  `:ok` or `{:error, reason}`; invalid messages are rejected and never
  delivered.
  """
  @spec dispatch(target(), t() | keyword() | map() | tuple()) :: :ok | {:error, term()}
  def dispatch(target, message) do
    case deliver(target, message) do
      {:ok, _envelope} ->
        :ok

      {:error, reason} = error ->
        Logger.debug(fn ->
          "[Dala.Message] dropping message for #{inspect(target)}: #{inspect(reason)}"
        end)

        error
    end
  end

  @doc """
  Best-effort fire-and-forget dispatch.

  Mirrors `Dala.Event.emit/5`: resolution or validation failures are logged
  and dropped, and the function always returns `:ok`.
  """
  @spec emit(target(), t() | keyword() | map() | tuple()) :: :ok
  def emit(target, message) do
    case deliver(target, message) do
      {:ok, _envelope} ->
        :ok

      {:error, reason} ->
        Logger.debug(fn ->
          "[Dala.Message] dropping message for #{inspect(target)}: #{inspect(reason)}"
        end)

        :ok
    end
  end

  @doc """
  Build and dispatch a `:dispatch` message to a target.

  Options:

    * `:source` - source struct/map/keyword list; overrides the default
      source identity
    * `:source_id` / `:source_kind` - convenience source overrides when
      `:source` is not given
    * `:channel` - typed topic or binary topic (default `{:dispatch, :direct}`)
    * `:meta` - metadata map
    * `:reply_to` / `:correlation_id` - metadata conveniences merged over
      `:meta`

  Returns `:ok` or `{:error, reason}`. Validation and target-resolution
  failures are returned without delivery or tracing.
  """
  @spec send(target(), atom(), term(), keyword()) :: :ok | {:error, term()}
  def send(target, event, payload \\ nil, opts \\ [])

  def send(target, event, payload, opts) when is_list(opts) do
    with {:ok, message} <- build_dispatch(event, payload, opts, {:dispatch, :direct}) do
      dispatch(target, message)
    end
  end

  def send(_target, _event, _payload, _opts), do: {:error, :invalid_options}

  @doc """
  Reply to a received contract message.

  Unwraps and validates the original message, requires `meta.reply_to`, and
  dispatches a new `:dispatch` message to that target. The original
  `correlation_id` is preserved when present; `opts[:meta]` is merged and
  `:reply_to`/`:correlation_id` options override metadata keys. The reply
  channel defaults to the original message's channel.

  Returns `:ok` or `{:error, reason}`. Missing reply-to metadata returns
  `{:error, :missing_reply_to}`.
  """
  @spec reply(term(), atom(), term(), keyword()) :: :ok | {:error, term()}
  def reply(message, event, payload \\ nil, opts \\ [])

  def reply(message, event, payload, opts) when is_list(opts) do
    with {:ok, original} <- unwrap(message),
         {:ok, reply_to} <- reply_to(original) do
      attrs = [
        kind: :dispatch,
        source: source_from_opts(opts),
        channel: Keyword.get(opts, :channel) || original.channel,
        event: event,
        payload: payload,
        meta: reply_meta(original, opts)
      ]

      with {:ok, reply_message} <- new(attrs) do
        dispatch(reply_to, reply_message)
      end
    end
  end

  def reply(_message, _event, _payload, _opts), do: {:error, :invalid_options}

  @doc """
  Default source identity for the calling process.

  A registered screen becomes a `:ui` source identified by its registered
  name (or screen module when unnamed). Other processes use their registered
  process name as a `:service` source, falling back to `:service` with id
  `:process`.
  """
  @spec default_source() :: Source.t()
  def default_source do
    case screen_source() do
      {:ok, source} ->
        source

      :error ->
        case registered_process_name() do
          nil -> %Source{kind: :service, id: :process, pid: self()}
          name -> %Source{kind: :service, id: name, pid: self()}
        end
    end
  end

  @doc """
  Resolve the source for an options keyword list.

  Uses `:source` when provided, otherwise `:source_id` (with optional
  `:source_kind`, default `:service`), otherwise `default_source/0`.
  """
  @spec source_from_opts(keyword()) :: term()
  def source_from_opts(opts) when is_list(opts) do
    case Keyword.get(opts, :source) do
      nil ->
        case Keyword.fetch(opts, :source_id) do
          {:ok, id} ->
            %Source{
              kind: Keyword.get(opts, :source_kind, :service),
              id: id,
              pid: self()
            }

          :error ->
            default_source()
        end

      source ->
        source
    end
  end

  @doc """
  Build message metadata from `:meta` and the `:reply_to` /
  `:correlation_id` convenience options.

  Non-map `:meta` values are returned unchanged so `new/1` reports
  `{:error, {:invalid_meta, value}}`.
  """
  @spec build_meta(keyword()) :: term()
  def build_meta(opts) when is_list(opts) do
    opts
    |> Keyword.get(:meta, %{})
    |> merge_meta(opts)
  end

  @doc """
  Merge `:reply_to` and `:correlation_id` options into a metadata map.

  Explicit options override existing keys. Non-map metadata is returned
  unchanged so `new/1` can report a validation error.
  """
  @spec merge_meta(term(), keyword()) :: term()
  def merge_meta(meta, opts) when is_map(meta) and is_list(opts) do
    meta
    |> put_meta_option(opts, :reply_to)
    |> put_meta_option(opts, :correlation_id)
  end

  def merge_meta(meta, _opts), do: meta

  @doc """
  Convert a canonical UI event envelope to a process message.

  Returns `{:error, :not_an_event}` for terms that are not
  `{:dala_event, %Dala.Event.Address{}, event, payload}`.
  """
  @spec from_event(term(), keyword()) :: {:ok, t()} | {:error, term()}
  def from_event(event, opts \\ [])

  def from_event({:dala_event, %Address{} = address, event, payload}, opts)
      when is_atom(event) and not is_nil(event) do
    source =
      Keyword.get(opts, :source) ||
        %Source{
          kind: :ui,
          id: source_id(address.screen),
          pid: if(is_pid(address.screen), do: address.screen, else: nil)
        }

    meta =
      Map.merge(
        %{address: address, screen: address.screen},
        meta_to_map(Keyword.get(opts, :meta, %{}))
      )

    channel = Keyword.get(opts, :channel, {:ui, address.widget})

    new(
      kind: :ui_event,
      source: source,
      channel: channel,
      event: event,
      payload: payload,
      meta: meta
    )
  end

  def from_event(_other, _opts), do: {:error, :not_an_event}

  @doc """
  Convert a UI event-derived process message back to its canonical event envelope.

  The original address is restored from the message metadata.
  """
  @spec to_event(term()) :: {:ok, {:dala_event, Address.t(), atom(), term()}} | {:error, term()}
  def to_event(%__MODULE__{
        kind: :ui_event,
        meta: %{address: %Address{} = address},
        event: event,
        payload: payload
      })
      when is_atom(event) and not is_nil(event) do
    {:ok, {:dala_event, address, event, payload}}
  end

  def to_event({:dala_message, %__MODULE__{} = message}), do: to_event(message)

  def to_event(%__MODULE__{kind: :ui_event}), do: {:error, :missing_ui_address}
  def to_event(_), do: {:error, :not_a_ui_message}

  defp deliver(target, message) do
    with {:ok, {:dala_message, envelope} = wire} <- to_envelope(message),
         {:ok, pid} <- resolve_target(target) do
      Kernel.send(pid, wire)
      Dala.Message.Trace.broadcast(envelope)
      {:ok, wire}
    end
  end

  defp resolve_target({:screen, identifier}), do: Dala.Screen.Manager.resolve(identifier)

  defp resolve_target(target) do
    Dala.Event.Target.resolve(target, %{screen_pid: self(), component_chain: []})
  end

  defp build_dispatch(event, payload, opts, default_channel) do
    new(
      kind: :dispatch,
      source: source_from_opts(opts),
      channel: Keyword.get(opts, :channel) || default_channel,
      event: event,
      payload: payload,
      meta: build_meta(opts)
    )
  end

  defp reply_to(%__MODULE__{meta: %{reply_to: reply_to}}) when not is_nil(reply_to),
    do: {:ok, reply_to}

  defp reply_to(%__MODULE__{}), do: {:error, :missing_reply_to}

  defp reply_meta(%__MODULE__{meta: original_meta}, opts) do
    base =
      case Keyword.get(opts, :meta, %{}) do
        meta when is_map(meta) ->
          preserved =
            if Map.has_key?(original_meta, :correlation_id) do
              %{correlation_id: Map.get(original_meta, :correlation_id)}
            else
              %{}
            end

          Map.merge(preserved, meta)

        other ->
          other
      end

    merge_meta(base, opts)
  end

  defp screen_source do
    case Dala.Screen.Manager.info(self()) do
      {:ok, %{name: name, module: module}} ->
        {:ok, %Source{kind: :ui, id: name || module, pid: self()}}

      _ ->
        :error
    end
  end

  defp registered_process_name do
    case Process.info(self(), :registered_name) do
      {:registered_name, name} when is_atom(name) and not is_nil(name) -> name
      _ -> nil
    end
  end

  defp put_meta_option(meta, opts, key) do
    case Keyword.fetch(opts, key) do
      {:ok, value} -> Map.put(meta, key, value)
      :error -> meta
    end
  end

  defp to_envelope(%__MODULE__{} = message), do: wrap(message)
  defp to_envelope({:dala_message, %__MODULE__{}} = envelope), do: wrap(envelope)

  defp to_envelope(attrs) when is_list(attrs) or is_map(attrs) do
    with {:ok, message} <- new(attrs), do: wrap(message)
  end

  defp to_envelope(_), do: {:error, :invalid_message}

  defp normalize_source(%Source{} = source) do
    case Source.validate(source) do
      :ok -> {:ok, source}
      {:error, reason} -> {:error, {:invalid_source, reason}}
    end
  end

  defp normalize_source(attrs) when is_list(attrs) or is_map(attrs) do
    case Source.new(attrs) do
      {:ok, source} -> {:ok, source}
      {:error, reason} -> {:error, {:invalid_source, reason}}
    end
  end

  defp normalize_source(nil), do: {:error, :missing_source}
  defp normalize_source(_), do: {:error, :invalid_source}

  defp validate_source(%Source{} = source) do
    case Source.validate(source) do
      :ok -> :ok
      {:error, reason} -> {:error, {:invalid_source, reason}}
    end
  end

  defp validate_source(_), do: {:error, :missing_source}

  defp validate_version(@version), do: :ok
  defp validate_version(other), do: {:error, {:unsupported_version, other}}

  defp validate_kind(kind) when kind in @kinds, do: :ok
  defp validate_kind(kind), do: {:error, {:invalid_kind, kind}}

  defp validate_event(event) when is_atom(event) and not is_nil(event), do: :ok
  defp validate_event(event), do: {:error, {:invalid_event, event}}

  defp validate_meta(meta) when is_map(meta), do: :ok
  defp validate_meta(meta), do: {:error, {:invalid_meta, meta}}

  defp match_filter?(message, {:source, filter}) when is_list(filter) or is_map(filter) do
    source_map =
      case message.source do
        %Source{} = source -> Source.to_map(source)
        other -> other
      end

    if is_map(source_map) do
      filter
      |> Map.new()
      |> Enum.all?(fn {key, value} -> Map.get(source_map, key) == value end)
    else
      false
    end
  end

  defp match_filter?(message, {field, value}) do
    case field do
      :kind -> message.kind == value
      :source -> message.source == value
      :channel -> message.channel == value
      :event -> message.event == value
      :payload -> message.payload == value
      :meta -> message.meta == value
      :version -> message.version == value
      _ -> false
    end
  end

  defp source_to_map(%Source{} = source), do: Source.to_map(source)
  defp source_to_map(other), do: other

  defp source_id(screen) when is_pid(screen), do: :screen
  defp source_id(screen), do: screen

  defp meta_to_map(meta) when is_map(meta), do: meta
  defp meta_to_map(meta) when is_list(meta), do: Map.new(meta)
  defp meta_to_map(_), do: %{}

  defp format_source(%Source{kind: kind, id: id}), do: "#{kind}:#{inspect(id)}"
  defp format_source(other), do: inspect(other)

  defp format_channel(channel) when is_binary(channel), do: channel

  defp format_channel({namespace, key}) when is_atom(namespace) do
    "#{namespace}:#{format_id(key)}"
  end

  defp format_channel(channel), do: inspect(channel)

  defp format_atom(atom) when is_atom(atom), do: Atom.to_string(atom)
  defp format_atom(other), do: inspect(other)

  defp format_id(id) when is_binary(id), do: id
  defp format_id(id) when is_atom(id), do: Atom.to_string(id)
  defp format_id(id), do: inspect(id)
end

defimpl String.Chars, for: Dala.Message do
  @spec to_string(Dala.Message.t()) :: String.t()
  def to_string(message), do: Dala.Message.format(message)
end

defimpl Inspect, for: Dala.Message do
  import Inspect.Algebra

  @spec inspect(Dala.Message.t(), Inspect.Opts.t()) :: Inspect.Algebra.t()
  def inspect(message, _opts) do
    concat([Dala.Message.format(message)])
  end
end

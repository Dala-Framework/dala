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

  require Logger

  @version 1
  @kinds [:ui_event, :device, :platform, :pubsub, :dispatch, :internal]

  @type kind :: :ui_event | :device | :platform | :pubsub | :dispatch | :internal
  @type channel :: binary() | {namespace :: atom(), key :: term()}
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

  Targets accept a pid, a registered process name, or a `{:via, mod, key}`
  tuple. The message may be a `%Dala.Message{}`, a `{:dala_message, _}`
  envelope, or attributes accepted by `new/1`. Returns `:ok` or
  `{:error, reason}`; invalid messages are rejected and never delivered.
  """
  @spec dispatch(pid() | atom() | {:via, module(), term()}, t() | keyword() | map() | tuple()) ::
          :ok | {:error, term()}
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
  @spec emit(pid() | atom() | {:via, module(), term()}, t() | keyword() | map() | tuple()) :: :ok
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
         {:ok, pid} <-
           Dala.Event.Target.resolve(target, %{screen_pid: self(), component_chain: []}) do
      send(pid, wire)
      Dala.Message.Trace.broadcast(envelope)
      {:ok, wire}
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

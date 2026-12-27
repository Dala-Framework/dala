defmodule Dala.Message.Source do
  @moduledoc """
  Identifies where a `Dala.Message` originated.

  `kind` is a finite vocabulary (`:ui`, `:service`, `:native`, `:device`).
  `id` identifies the sender (module, registered name, subsystem, etc.) and
  follows the same id rules as `Dala.Event.Address`: pids, refs, and functions
  are not allowed. `pid` is an optional local process identifier kept out of
  the portable id field.
  """

  alias Dala.Event.Address

  @kinds [:ui, :service, :native, :device]

  @type kind :: :ui | :service | :native | :device
  @type t :: %__MODULE__{kind: kind(), id: term(), pid: pid() | nil}

  @enforce_keys [:kind, :id]
  defstruct kind: :service, id: nil, pid: nil

  @doc """
  Build and validate a message source from a keyword list or map.

  Returns `{:ok, source}` or `{:error, reason}`.
  """
  @spec new(keyword() | map()) :: {:ok, t()} | {:error, term()}
  def new(attrs) when is_list(attrs) or is_map(attrs) do
    attrs = Map.new(attrs)

    source = %__MODULE__{
      kind: Map.get(attrs, :kind, :service),
      id: Map.get(attrs, :id),
      pid: Map.get(attrs, :pid)
    }

    case validate(source) do
      :ok -> {:ok, source}
      {:error, reason} -> {:error, reason}
    end
  end

  def new(_), do: {:error, :invalid_source}

  @doc "Build a source or raise `ArgumentError` on invalid input."
  @spec new!(keyword() | map()) :: t()
  def new!(attrs) do
    case new(attrs) do
      {:ok, source} -> source
      {:error, reason} -> raise ArgumentError, "invalid Dala.Message.Source: #{inspect(reason)}"
    end
  end

  @doc "Validate a source struct."
  @spec validate(t()) :: :ok | {:error, term()}
  def validate(%__MODULE__{kind: kind, id: id, pid: pid}) do
    cond do
      kind not in @kinds ->
        {:error, {:invalid_source_kind, kind}}

      true ->
        case Address.validate_id(id) do
          :ok ->
            if is_nil(pid) or is_pid(pid) do
              :ok
            else
              {:error, :invalid_source_pid}
            end

          {:error, reason} ->
            {:error, {:invalid_source_id, reason}}
        end
    end
  end

  def validate(_), do: {:error, :invalid_source}

  @doc "Convert a source to a plain map."
  @spec to_map(t()) :: map()
  def to_map(%__MODULE__{} = source) do
    %{kind: source.kind, id: source.id, pid: source.pid}
  end
end

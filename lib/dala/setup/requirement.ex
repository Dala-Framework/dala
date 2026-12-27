defmodule Dala.Setup.Requirement do
  @moduledoc """
  Declarative setup requirement used by `Dala.Setup` feature checks and fixes.
  """

  @enforce_keys [:id, :feature, :platform, :scope, :description, :check]
  defstruct [:id, :feature, :platform, :scope, :description, :fix, :check, :apply]

  @type status :: :ok | :missing | :unsupported | :error
  @type platform :: :ios | :android | :runtime | :all
  @type scope :: :project | :runtime
  @type result :: %{
          id: atom(),
          feature: atom(),
          platform: platform(),
          scope: scope(),
          status: status(),
          detail: String.t() | nil,
          fix: String.t() | nil
        }

  @type t :: %__MODULE__{
          id: atom(),
          feature: atom(),
          platform: platform(),
          scope: scope(),
          description: String.t(),
          fix: String.t() | nil,
          check: (map() -> term()),
          apply: (map() -> term()) | nil
        }

  @spec new(
          atom(),
          atom(),
          platform(),
          scope(),
          String.t(),
          String.t() | nil,
          (map() -> term()),
          (map() -> term()) | nil
        ) :: t()
  def new(id, feature, platform, scope, description, fix, check, apply \\ nil) do
    %__MODULE__{
      id: id,
      feature: feature,
      platform: platform,
      scope: scope,
      description: description,
      fix: fix,
      check: check,
      apply: apply
    }
  end

  @spec evaluate(t(), map()) :: result()
  def evaluate(%__MODULE__{} = requirement, context) do
    raw =
      try do
        requirement.check.(context)
      rescue
        error -> {:error, Exception.message(error)}
      catch
        kind, reason -> {:error, "#{kind}: #{inspect(reason)}"}
      end

    {status, detail, fix} = normalize_check(raw, requirement.fix)

    %{
      id: requirement.id,
      feature: requirement.feature,
      platform: requirement.platform,
      scope: requirement.scope,
      status: status,
      detail: detail,
      fix: fix
    }
  end

  @spec apply(t(), map()) :: :ok | {:error, term()}
  def apply(%__MODULE__{apply: nil, fix: fix}, _context) do
    {:error, fix || "manual fix required"}
  end

  def apply(%__MODULE__{apply: apply_fun}, context) do
    try do
      case apply_fun.(context) do
        :ok -> :ok
        {:ok, _message} -> :ok
        {:error, reason} -> {:error, reason}
        other -> {:error, "unexpected apply result: #{inspect(other)}"}
      end
    rescue
      error -> {:error, Exception.message(error)}
    catch
      kind, reason -> {:error, "#{kind}: #{inspect(reason)}"}
    end
  end

  defp normalize_check(:ok, _default_fix), do: {:ok, nil, nil}
  defp normalize_check(true, _default_fix), do: {:ok, nil, nil}

  defp normalize_check({:ok, detail}, _default_fix),
    do: {:ok, to_detail(detail), nil}

  defp normalize_check(false, default_fix),
    do: {:missing, "requirement not met", default_fix}

  defp normalize_check({:missing, detail}, default_fix),
    do: {:missing, to_detail(detail), default_fix}

  defp normalize_check({:missing, detail, fix}, _default_fix),
    do: {:missing, to_detail(detail), fix}

  defp normalize_check({:unsupported, detail}, _default_fix),
    do: {:unsupported, to_detail(detail), nil}

  defp normalize_check({:error, detail}, default_fix),
    do: {:error, to_detail(detail), default_fix}

  defp normalize_check({:error, detail, fix}, _default_fix),
    do: {:error, to_detail(detail), fix}

  defp normalize_check(other, default_fix),
    do: {:error, "unexpected check result: #{inspect(other)}", default_fix}

  defp to_detail(nil), do: nil
  defp to_detail(detail) when is_binary(detail), do: detail
  defp to_detail(detail), do: inspect(detail)
end

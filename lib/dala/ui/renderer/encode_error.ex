defmodule Dala.Ui.Renderer.EncodeError do
  @moduledoc """
  Raised when a UI property cannot be represented on the binary protocol.
  """

  defexception [:tag, :value, :reason]

  @impl true
  def message(%__MODULE__{tag: tag, value: value, reason: reason}) do
    "cannot encode property tag #{tag} (#{reason}): #{inspect(value)}"
  end
end

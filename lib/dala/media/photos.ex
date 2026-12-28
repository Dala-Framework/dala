defmodule Dala.Media.Photos do
  @compile {:nowarn_undefined, [:Nx]}
  @moduledoc """
  Photo / video library picker.
  """

  @spec pick(Dala.Socket.t(), keyword()) :: Dala.Socket.t()
  def pick(socket, opts \\ []) do
    max = Keyword.get(opts, :max, 1)
    types = Keyword.get(opts, :types, [:image]) |> Enum.map(&Atom.to_string/1)
    native().photos_pick(max, types)
    socket
  end

  defp native, do: Application.get_env(:dala, :native_module, Dala.Platform.Native)
end

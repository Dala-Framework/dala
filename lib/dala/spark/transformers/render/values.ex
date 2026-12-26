defmodule Dala.Spark.Transformers.Render.Values do
  @moduledoc false

  # Pure helpers for @ref interpolation and prop value AST generation.
  # Used by Dala.Spark.Transformers.Render.

  @at_ref_regex Regex.compile!("@([a-zA-Z_]\\w*)")

  @spec process_at_refs_in_string(String.t()) ::
          {:literal, Macro.t()} | {:interpolated, Macro.t()}
  def process_at_refs_in_string(string) do
    matches =
      Regex.scan(@at_ref_regex, string, return: :index)
      |> Enum.map(fn [{start, len}, {key_start, key_len}] ->
        %{
          full_start: start,
          full_end: start + len,
          key_start: key_start,
          key_len: key_len
        }
      end)

    if matches == [] do
      {:literal, Macro.escape(string)}
    else
      parts = build_interpolation_parts(string, matches)
      {:interpolated, parts}
    end
  end

  defp build_interpolation_parts(string, matches) do
    segments =
      matches
      |> Enum.reduce({0, []}, fn match, {offset, acc} ->
        literal_before = binary_part(string, offset, match.full_start - offset)
        key = binary_part(string, match.key_start, match.key_len)
        key_atom = String.to_atom(key)

        acc =
          acc
          |> maybe_add_literal(literal_before)
          |> Kernel.++([
            quote(do: to_string(unquote(Macro.var(:assigns, nil))[unquote(key_atom)]))
          ])

        {match.full_end, acc}
      end)
      |> then(fn {offset, acc} ->
        trailing = binary_part(string, offset, byte_size(string) - offset)
        maybe_add_literal(acc, trailing)
      end)

    case segments do
      [single] -> single
      multiple -> combine_with_concat(multiple)
    end
  end

  defp maybe_add_literal(acc, ""), do: acc
  defp maybe_add_literal(acc, literal), do: acc ++ [literal]

  defp combine_with_concat([a, b | rest]) do
    base = quote(do: unquote(a) <> unquote(b))

    Enum.reduce(rest, base, fn part, acc ->
      quote(do: unquote(acc) <> unquote(part))
    end)
  end

  @spec build_value_ast(term(), atom() | nil) :: Macro.t()
  def build_value_ast(value, key \\ nil)

  def build_value_ast(value, _key) when is_binary(value) do
    case process_at_refs_in_string(value) do
      {:literal, literal} -> literal
      {:interpolated, ast} -> ast
    end
  end

  def build_value_ast({:dala_ref, name}, _key),
    do: quote(do: unquote(Macro.var(:assigns, nil))[unquote(name)])

  def build_value_ast({:loop_ref, _var, _field} = marker, _key), do: Macro.escape(marker)
  def build_value_ast({:loop_ref, _var} = marker, _key), do: Macro.escape(marker)

  def build_value_ast(value, _key) when is_function(value, 1),
    do:
      quote(
        do:
          Dala.Ui.Renderer.resolve_prop(
            unquote(Macro.escape(value)),
            unquote(Macro.var(:assigns, nil))
          )
      )

  def build_value_ast({:defui_arg, var}, _key) when is_atom(var), do: {var, [], nil}

  def build_value_ast({:defui_arg_path, var, field}, _key)
      when is_atom(var) and is_atom(field),
      do: quote(do: Map.get(unquote({var, [], nil}), unquote(field)))

  def build_value_ast({:fn, _, _} = fn_ast, _key),
    do:
      quote(do: Dala.Ui.Renderer.resolve_prop(unquote(fn_ast), unquote(Macro.var(:assigns, nil))))

  def build_value_ast({a, b}, _key) do
    quote do: {unquote(build_value_ast(a, nil)), unquote(build_value_ast(b, nil))}
  end

  def build_value_ast({:{}, _, elems}, _key) do
    asts = Enum.map(elems, &build_value_ast(&1, nil))
    {:{}, [], asts}
  end

  def build_value_ast(value, _key) when is_list(value) do
    Enum.map(value, &build_value_ast(&1, nil))
  end

  def build_value_ast(value, _key) when is_map(value) do
    pairs =
      Enum.map(value, fn {k, v} ->
        {build_value_ast(k, nil), build_value_ast(v, nil)}
      end)

    {:%{}, [], pairs}
  end

  def build_value_ast(value, _key), do: Macro.escape(value)
end

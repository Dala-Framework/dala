defmodule Dala.Spark.Transformers.Render.Values do
  @moduledoc false

  # Pure helpers for @ref interpolation and prop value AST generation.
  # Used by Dala.Spark.Transformers.Render.

  @at_ref_regex Regex.compile!("@([a-zA-Z_]\\w*(?:\\.[a-zA-Z_]\\w*)*)")
  @assigns_var Macro.var(:assigns, nil)

  @spec process_at_refs_in_string(String.t()) ::
          {:literal, Macro.t()} | {:interpolated, Macro.t()}
  def process_at_refs_in_string(string) do
    matches =
      Regex.scan(@at_ref_regex, string, return: :index)
      |> Enum.map(fn [{start, len} | captures] ->
        [capture] = captures
        {key_start, key_len} = capture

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
        path = key |> String.split(".") |> Enum.map(&String.to_atom/1)

        acc =
          acc
          |> maybe_add_literal(literal_before)
          |> Kernel.++([ref_value_ast(path)])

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

  defp ref_value_ast([name]) do
    quote(do: to_string(unquote(@assigns_var)[unquote(name)]))
  end

  defp ref_value_ast(path) do
    quote do
      to_string(
        Dala.Renderer.fetch_path(
          unquote(@assigns_var),
          unquote(Macro.escape(path))
        )
      )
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

  def build_value_ast({:dala_ref, name}, _key) when is_atom(name),
    do: quote(do: unquote(@assigns_var)[unquote(name)])

  def build_value_ast({:dala_ref, path}, _key) when is_list(path) do
    quote do
      Dala.Renderer.fetch_path(unquote(@assigns_var), unquote(Macro.escape(path)))
    end
  end

  def build_value_ast({:loop_ref, var}, _key) when is_atom(var),
    do: Macro.var(var, nil)

  def build_value_ast({:loop_ref, var, field}, _key) when is_atom(var) do
    path = if is_atom(field), do: [field], else: field

    quote do
      Dala.Renderer.fetch_path(unquote(Macro.var(var, nil)), unquote(Macro.escape(path)))
    end
  end

  def build_value_ast({:defui_arg, var}, _key) when is_atom(var),
    do: Macro.var(var, nil)

  def build_value_ast({:defui_arg_path, var, field}, _key)
      when is_atom(var) and (is_atom(field) or is_list(field)) do
    path = if is_atom(field), do: [field], else: field

    quote do
      Dala.Renderer.fetch_path(unquote(Macro.var(var, nil)), unquote(Macro.escape(path)))
    end
  end

  # Condition/expression IR: binary and unary operators over compiled operands.
  def build_value_ast({:op, op, args}, _key) when is_atom(op) and is_list(args) do
    {op, [], Enum.map(args, &build_value_ast(&1, nil))}
  end

  # Map literal AST converted into IR so refs/loop vars inside maps resolve.
  def build_value_ast({:map_ir, pairs}, _key) when is_list(pairs) do
    converted =
      Enum.map(pairs, fn {k, v} ->
        {build_value_ast(k, nil), build_value_ast(v, nil)}
      end)

    {:%{}, [], converted}
  end

  def build_value_ast(value, _key) when is_function(value, 1),
    do:
      quote(
        do:
          Dala.Renderer.resolve_prop(
            unquote(Macro.escape(value)),
            unquote(@assigns_var)
          )
      )

  def build_value_ast({:fn, _, _} = fn_ast, _key),
    do: quote(do: Dala.Renderer.resolve_prop(unquote(fn_ast), unquote(@assigns_var)))

  def build_value_ast({:&, _, _} = capture_ast, _key),
    do: quote(do: Dala.Renderer.resolve_prop(unquote(capture_ast), unquote(@assigns_var)))

  def build_value_ast({a, b}, _key) do
    quote do: {unquote(build_value_ast(a, nil)), unquote(build_value_ast(b, nil))}
  end

  def build_value_ast({:{}, _, elems}, _key) do
    asts = Enum.map(elems, &build_value_ast(&1, nil))
    {:{}, [], asts}
  end

  # Generic AST expression node (ref-bearing expression converted by DSL parser).
  # Rebuild the node with children compiled through build_value_ast so embedded
  # markers (dala_ref/loop_ref/defui_arg/op/map_ir) resolve at render time.
  def build_value_ast({form, meta, args}, _key) when is_list(meta) and is_list(args) do
    {build_value_ast(form, nil), meta, Enum.map(args, &build_value_ast(&1, nil))}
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

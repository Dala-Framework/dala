defmodule Dala.Protocol.Schema do
  @moduledoc """
  Loads and validates the canonical Dala binary protocol schema.

  The schema at `priv/protocol/v5.json` is the single source of truth for the
  wire format. Code generators and tests derive tables from it.
  """

  import Bitwise

  @schema_rel_path Path.join(["priv", "protocol", "v5.json"])

  @type t :: map()

  @spec schema_path(Path.t()) :: Path.t()
  def schema_path(root \\ File.cwd!()) do
    Path.join(root, @schema_rel_path)
  end

  @spec load!(Path.t()) :: t()
  def load!(root \\ File.cwd!()) do
    path = schema_path(root)

    case File.read(path) do
      {:ok, json} ->
        json
        |> Jason.decode!()
        |> validate!()

      {:error, reason} ->
        raise "Unable to read protocol schema at #{path}: #{inspect(reason)}"
    end
  end

  @spec validate!(t()) :: t()
  def validate!(schema) when is_map(schema) do
    validate_header!(schema)
    validate_kinds!(schema)
    validate_property_tags!(schema)
    validate_scalar_markers!(schema)
    validate_event_kinds!(schema)
    validate_event_encoding!(schema)
    validate_limits!(schema)
    schema
  end

  defp validate_header!(schema) do
    header = schema["header"] || raise "schema missing header"
    fields = header["fields"] || []

    unless Enum.sum(Enum.map(fields, & &1["size"])) == header["size_bytes"] do
      raise "header field sizes do not sum to header.size_bytes"
    end

    cond do
      schema["version"] != 5 -> raise "schema version must be 5"
      schema["magic"] != [0xDA, 0xA1] -> raise "schema magic must be [218, 161]"
      true -> :ok
    end
  end

  defp validate_kinds!(schema) do
    kinds = schema["node_kinds"] || []
    ids = Enum.map(kinds, & &1["id"])
    names = Enum.map(kinds, & &1["name"])

    if length(Enum.uniq(ids)) != length(ids), do: raise("duplicate node kind ids")
    if length(Enum.uniq(names)) != length(names), do: raise("duplicate node kind names")

    sorted = Enum.sort(ids)
    max_id = get_in(schema, ["kind_rules", "max_id"]) || 255

    unless Enum.with_index(sorted) |> Enum.all?(fn {id, idx} -> id == idx end) do
      raise "node kind ids must be contiguous starting at 0"
    end

    if List.last(sorted) > max_id do
      raise "node kind id exceeds max_id #{max_id}"
    end
  end

  defp validate_property_tags!(schema) do
    tags = schema["property_tags"] || []
    raw_tags = Enum.map(tags, & &1["tag"])
    raw_names = Enum.map(tags, & &1["name"])
    aliases = Enum.flat_map(tags, fn t -> t["aliases"] || [] end)

    if length(Enum.uniq(raw_tags)) != length(raw_tags), do: raise("duplicate property tags")

    if length(Enum.uniq(raw_names ++ aliases)) != length(raw_names ++ aliases) do
      raise "duplicate property names or aliases"
    end

    valid_types = ~w(string f32 i32 u16 u64 bool enum8 json scalar)

    Enum.each(tags, fn tag ->
      unless tag["type"] in valid_types do
        raise "unknown property type #{inspect(tag["type"])} for tag #{tag["tag"]}"
      end

      if tag["type"] == "enum8" and not is_map(tag["values"]) do
        raise "enum8 tag #{tag["tag"]} missing values"
      end
    end)
  end

  defp validate_scalar_markers!(schema) do
    markers = schema["scalar_markers"] || raise "schema missing scalar_markers"
    names = ~w(string bool int64 float64)

    if MapSet.new(Map.keys(markers)) != MapSet.new(names) do
      raise "scalar_markers must define exactly #{Enum.join(names, ", ")}"
    end

    values = Enum.map(names, fn name -> Map.fetch!(markers, name) end)

    Enum.each(Enum.zip(names, values), fn {name, value} ->
      unless is_integer(value) and value >= 1 and value <= 255 do
        raise "scalar marker #{name} must be a non-zero u8"
      end
    end)

    if length(Enum.uniq(values)) != length(values) do
      raise "scalar markers must be unique"
    end
  end

  defp validate_event_kinds!(schema) do
    kinds = schema["event_kinds"] || raise "schema missing event_kinds"
    ids = Enum.map(kinds, & &1["id"])
    names = Enum.map(kinds, & &1["name"])

    if length(Enum.uniq(ids)) != length(ids), do: raise("duplicate event kind ids")
    if length(Enum.uniq(names)) != length(names), do: raise("duplicate event kind names")

    sorted = Enum.sort(ids)

    unless Enum.with_index(sorted) |> Enum.all?(fn {id, idx} -> id == idx end) do
      raise "event kind ids must be contiguous starting at 0"
    end

    if List.last(sorted) > 255, do: raise("event kind id exceeds u8")
  end

  defp validate_event_encoding!(schema) do
    enc = schema["event_encoding"] || raise "schema missing event_encoding"

    unless enc["entry_size_bytes"] == 9 do
      raise "event_encoding.entry_size_bytes must be 9"
    end
  end

  defp validate_limits!(schema) do
    limits = schema["limits"] || raise "schema missing limits"

    for key <-
          ~w(max_tree_depth max_node_count max_op_count max_props_per_node max_events_per_node max_children_per_node max_string_length max_events_payload) do
      value = limits[key]
      unless is_integer(value) and value > 0, do: raise("invalid limit #{key}")
    end
  end

  @spec kind_ids(t()) :: %{String.t() => non_neg_integer()}
  def kind_ids(schema), do: Map.new(schema["node_kinds"], &{&1["name"], &1["id"]})

  @spec kind_names_by_id(t()) :: %{non_neg_integer() => String.t()}
  def kind_names_by_id(schema), do: Map.new(schema["node_kinds"], &{&1["id"], &1["name"]})

  @spec property_tags(t()) :: %{String.t() => non_neg_integer()}
  def property_tags(schema) do
    Enum.reduce(schema["property_tags"], %{}, fn tag, acc ->
      acc = Map.put(acc, tag["name"], tag["tag"])

      Enum.reduce(tag["aliases"] || [], acc, fn alias_name, inner ->
        Map.put(inner, alias_name, tag["tag"])
      end)
    end)
  end

  @spec property_types(t()) :: %{non_neg_integer() => String.t()}
  def property_types(schema), do: Map.new(schema["property_tags"], &{&1["tag"], &1["type"]})

  @spec scalar_markers(t()) :: %{String.t() => non_neg_integer()}
  def scalar_markers(schema), do: schema["scalar_markers"]

  @spec property_by_tag(t()) :: %{non_neg_integer() => map()}
  def property_by_tag(schema), do: Map.new(schema["property_tags"], &{&1["tag"], &1})

  @spec field_mask_bits(t()) :: %{String.t() => non_neg_integer()}
  def field_mask_bits(schema) do
    schema["property_tags"]
    |> Enum.filter(fn tag -> tag["tag"] <= get_in(schema, ["field_mask", "max_tag"]) end)
    |> Enum.reduce(%{}, fn tag, acc ->
      bit = 1 <<< (tag["tag"] - 1)
      acc = Map.put(acc, tag["name"], bit)

      Enum.reduce(tag["aliases"] || [], acc, fn alias_name, inner ->
        Map.put(inner, alias_name, bit)
      end)
    end)
  end

  @spec event_kind_ids(t()) :: %{String.t() => non_neg_integer()}
  def event_kind_ids(schema), do: Map.new(schema["event_kinds"], &{&1["name"], &1["id"]})

  @spec event_kind_names_by_id(t()) :: %{non_neg_integer() => String.t()}
  def event_kind_names_by_id(schema), do: Map.new(schema["event_kinds"], &{&1["id"], &1["name"]})

  @spec opcodes(t()) :: %{String.t() => non_neg_integer()}
  def opcodes(schema), do: schema["opcodes"]
end

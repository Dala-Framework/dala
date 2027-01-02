defmodule Dala.Protocol.ScalarParityTest do
  use ExUnit.Case, async: true
  import Bitwise

  alias Dala.Protocol.Generator
  alias Dala.Protocol.Schema
  alias Dala.Ui.Renderer.Protocol

  @generated %{
    rust: "native/dala_nif/src/protocol_generated.rs",
    java: "android/src/main/java/com/example/dala/DalaProtocol.java",
    objc: "ios/DalaProtocol.h"
  }

  test "tag 25 scalar markers and value-type table match v5.json in every target" do
    schema = Schema.load!()
    markers = Schema.scalar_markers(schema)

    assert Protocol.property_type(25) == "scalar"
    assert Protocol.property_to_tag(:value) == 25
    assert Protocol.property_to_tag(:selected_value) == 25
    assert Protocol.field_mask_bit(:value) == 1 <<< 24
    assert Protocol.field_mask_bit(:selected_value) == 1 <<< 24

    expected = Map.new(markers, fn {name, marker} -> {String.to_atom(name), marker} end)
    inverse = Map.new(markers, fn {name, marker} -> {marker, String.to_atom(name)} end)

    assert Protocol.scalar_markers() == expected
    assert Protocol.scalar_marker_to_type_map() == inverse

    for {type, marker} <- markers do
      token = String.to_atom(type)
      assert Protocol.scalar_marker(token) == marker
      assert Protocol.scalar_type(marker) == token
    end

    assert scalar_parity_errors(File.cwd!()) == []
    assert Generator.stale_files() == []
  end

  test "divergent generated scalar marker is reported with the value type" do
    tmp_root =
      Path.join(System.tmp_dir!(), "dala-scalar-parity-#{System.unique_integer([:positive])}")

    File.mkdir_p!(Path.join(tmp_root, "priv/protocol"))
    File.cp!(Schema.schema_path(), Schema.schema_path(tmp_root))

    try do
      Generator.write!(tmp_root)
      assert scalar_parity_errors(tmp_root) == []

      java = Path.join(tmp_root, "android/src/main/java/com/example/dala/DalaProtocol.java")
      content = File.read!(java)

      divergent =
        String.replace(content, "SCALAR_MARKER_BOOL = 0x02;", "SCALAR_MARKER_BOOL = 0x7F;")

      refute divergent == content
      File.write!(java, divergent)

      errors = scalar_parity_errors(tmp_root)
      assert Enum.any?(errors, &(&1 =~ "java SCALAR_MARKER bool"))
      assert Enum.any?(errors, &(&1 =~ "0x7F"))

      assert Generator.stale_files(tmp_root) == [
               "android/src/main/java/com/example/dala/DalaProtocol.java"
             ]
    after
      File.rm_rf!(tmp_root)
    end
  end

  defp scalar_parity_errors(root) do
    schema = Schema.load!(root)
    expected = schema_markers(schema)

    Enum.flat_map(@generated, fn {target, rel_path} ->
      path = Path.join(root, rel_path)

      case File.read(path) do
        {:ok, source} ->
          parsed = parse_target(target, source)

          for {type, marker} <- expected,
              target_map <- [:constants, :to_type, :from_type],
              actual = Map.get(parsed[target_map] || %{}, type),
              actual != marker do
            "#{target} #{table_name(target_map)} #{type}: expected #{hex(marker)}, got #{format_actual(actual)}"
          end

        {:error, reason} ->
          ["#{target}: unable to read #{rel_path}: #{inspect(reason)}"]
      end
    end)
  end

  defp schema_markers(schema) do
    schema
    |> Schema.scalar_markers()
    |> Enum.map(fn {type, marker} -> {String.to_atom(type), marker} end)
  end

  defp parse_target(:rust, source) do
    %{
      constants:
        key_hex_pairs(source, ~r/pub const SCALAR_MARKER_([A-Z0-9_]+): u8 = (0x[0-9A-Fa-f]+);/),
      to_type:
        value_hex_pairs(
          section(source, "pub fn scalar_type_name", "pub fn scalar_marker_for"),
          ~r/(0x[0-9A-Fa-f]+) => Some\("([a-z0-9_]+)"\)/
        ),
      from_type:
        key_hex_pairs(
          section(source, "pub fn scalar_marker_for", nil),
          ~r/"([a-z0-9_]+)" => Some\((0x[0-9A-Fa-f]+)\)/
        )
    }
  end

  defp parse_target(:java, source) do
    %{
      constants: key_hex_pairs(source, ~r/SCALAR_MARKER_([A-Z0-9_]+) = (0x[0-9A-Fa-f]+);/),
      to_type:
        value_hex_pairs(
          section(source, "scalarTypeName", "scalarMarkerFor"),
          ~r/case (0x[0-9A-Fa-f]+): return "([a-z0-9_]+)";/
        ),
      from_type:
        key_hex_pairs(
          section(source, "scalarMarkerFor", nil),
          ~r/case "([a-z0-9_]+)": return (0x[0-9A-Fa-f]+);/
        )
    }
  end

  defp parse_target(:objc, source) do
    %{
      constants:
        key_hex_pairs(source, ~r/#define DALA_SCALAR_MARKER_([A-Z0-9_]+) (0x[0-9A-Fa-f]+)/),
      to_type:
        value_hex_pairs(
          section(source, "DalaScalarTypeName", nil),
          ~r/case (0x[0-9A-Fa-f]+): return "([a-z0-9_]+)";/
        ),
      from_type: %{}
    }
  end

  defp parse_target(_target, _source), do: %{}

  defp key_hex_pairs(source, regex) do
    Regex.scan(regex, source)
    |> Map.new(fn [_, key, hex] ->
      {key |> String.downcase() |> String.to_atom(), parse_hex!(hex)}
    end)
  end

  defp value_hex_pairs(source, regex) do
    Regex.scan(regex, source)
    |> Map.new(fn [_, hex, key] ->
      {key |> String.downcase() |> String.to_atom(), parse_hex!(hex)}
    end)
  end

  defp parse_hex!(value) do
    String.to_integer(String.replace_prefix(value, "0x", ""), 16)
  end

  defp section(source, start_marker, end_marker) do
    [_before, rest] = String.split(source, start_marker, parts: 2)

    case end_marker do
      nil -> rest
      marker -> rest |> String.split(marker, parts: 2) |> hd()
    end
  end

  defp table_name(:constants), do: "SCALAR_MARKER"
  defp table_name(:to_type), do: "scalar type name table"
  defp table_name(:from_type), do: "scalar marker table"

  defp hex(value),
    do: "0x" <> (value |> Integer.to_string(16) |> String.pad_leading(2, "0") |> String.upcase())

  defp format_actual(nil), do: "missing"
  defp format_actual(value), do: hex(value)
end

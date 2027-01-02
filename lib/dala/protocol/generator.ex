defmodule Dala.Protocol.Generator do
  @moduledoc """
  Generates protocol constants for Elixir, Rust, Objective-C, and Java from
  `priv/protocol/v5.json`.

  Generated files are checked in; `stale/1` and `stale_files/1` let tests
  detect drift between the schema and checked-in constants.
  """

  alias Dala.Protocol.Schema

  @elixir_path "lib/dala/ui/renderer/protocol.ex"
  @rust_path "native/dala_nif/src/protocol_generated.rs"
  @objc_path "ios/DalaProtocol.h"
  @java_path "android/src/main/java/com/example/dala/DalaProtocol.java"

  @generated_paths [@elixir_path, @rust_path, @objc_path, @java_path]

  @spec generated_paths() :: [String.t()]
  def generated_paths, do: @generated_paths

  @spec generate(Schema.t()) :: %{String.t() => binary()}
  def generate(schema) do
    %{
      @elixir_path => elixir_source(schema),
      @rust_path => rust_source(schema),
      @objc_path => objc_source(schema),
      @java_path => java_source(schema)
    }
  end

  @spec generate_for_root(Path.t()) :: %{String.t() => binary()}
  def generate_for_root(root \\ File.cwd!()) do
    root
    |> Schema.load!()
    |> generate()
  end

  @spec write!(Path.t()) :: [Path.t()]
  def write!(root \\ File.cwd!()) do
    files = generate_for_root(root)

    Enum.map(files, fn {rel_path, content} ->
      path = Path.join(root, rel_path)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, content)
      path
    end)
  end

  @spec stale_files(Path.t()) :: [String.t()]
  def stale_files(root \\ File.cwd!()) do
    expected = generate_for_root(root)

    Enum.filter(@generated_paths, fn rel_path ->
      path = Path.join(root, rel_path)

      case File.read(path) do
        {:ok, content} -> content != Map.fetch!(expected, rel_path)
        {:error, _} -> true
      end
    end)
  end

  @doc "Generate only the Elixir protocol module source."
  @spec elixir_source(Schema.t()) :: binary()
  def elixir_source(schema) do
    kinds = schema["node_kinds"]
    tags = schema["property_tags"]
    kind_to_byte = Map.new(kinds, &{String.to_atom(&1["name"]), &1["id"]})
    byte_to_kind = Map.new(kinds, &{&1["id"], String.to_atom(&1["name"])})

    kind_order =
      kinds
      |> Enum.sort_by(& &1["id"])
      |> Enum.map(&String.to_atom(&1["name"]))

    event_kinds = schema["event_kinds"]
    event_kind_to_byte = Map.new(event_kinds, &{String.to_atom(&1["name"]), &1["id"]})
    byte_to_event_kind = Map.new(event_kinds, &{&1["id"], String.to_atom(&1["name"])})

    event_kind_order =
      event_kinds
      |> Enum.sort_by(& &1["id"])
      |> Enum.map(&String.to_atom(&1["name"]))

    prop_to_tag = atoms_map(Schema.property_tags(schema))
    tag_to_prop = Map.new(tags, &{&1["tag"], String.to_atom(&1["name"])})
    property_types = Schema.property_types(schema)
    field_mask_bits = atoms_map(Schema.field_mask_bits(schema))
    msg_types = atoms_map(schema["msg_types"])
    opcodes = atoms_map(schema["opcodes"])
    reserved = atoms_map(schema["reserved_opcodes"])

    enum_values =
      tags
      |> Enum.filter(&(&1["type"] == "enum8"))
      |> Map.new(fn tag -> {tag["tag"], atoms_map(tag["values"])} end)

    aliases =
      tags
      |> Enum.flat_map(fn tag ->
        Enum.map(tag["aliases"] || [], &{String.to_atom(&1), tag["tag"]})
      end)
      |> Map.new()

    scalar_markers = Schema.scalar_markers(schema)

    scalar_marker_map =
      scalar_markers
      |> Enum.map(fn {name, marker} -> {String.to_atom(name), marker} end)
      |> Map.new()

    scalar_marker_to_type_map =
      scalar_markers
      |> Map.new(fn {name, marker} -> {marker, String.to_atom(name)} end)

    limits = schema["limits"]
    layout_hash = schema["hashing"]["layout_hash"]

    source = """
    defmodule Dala.Ui.Renderer.Protocol do
      @moduledoc \"\"\"
      Generated protocol constants for Dala UI binary protocol v#{schema["version"]}.

      Source: `priv/protocol/v#{schema["version"]}.json`.
      Regenerate with `mix dala.protocol.gen`. Do not edit by hand.
      \"\"\"

      # credo:disable-for-this-file Credo.Check.Readability.Specs

      @version #{schema["version"]}
      @magic_byte_0 #{inspect(hd(schema["magic"]))}
      @magic_byte_1 #{inspect(Enum.at(schema["magic"], 1))}
      @header_size #{schema["header"]["size_bytes"]}
      @msg_types #{literal(msg_types)}
      @opcodes #{literal(opcodes)}
      @reserved_opcodes #{literal(reserved)}
      @kind_order #{literal(kind_order)}
      @kind_to_byte #{literal(kind_to_byte)}
      @byte_to_kind #{literal(byte_to_kind)}
      @event_kind_order #{literal(event_kind_order)}
      @event_kind_to_byte #{literal(event_kind_to_byte)}
      @byte_to_event_kind #{literal(byte_to_event_kind)}
      @event_binding_size 9
      @property_to_tag #{literal(prop_to_tag)}
      @tag_to_property #{literal(tag_to_prop)}
      @property_types #{literal(property_types)}
      @scalar_markers #{literal(scalar_marker_map)}
      @scalar_marker_to_type #{literal(scalar_marker_to_type_map)}
      @field_mask_bits #{literal(field_mask_bits)}
      @property_aliases #{literal(aliases)}
      @enum_values #{literal(enum_values)}
      @limits #{literal(atoms_map(limits))}
      @layout_hash_options #{literal(layout_hash_options(layout_hash))}

      @spec version() :: pos_integer()
      def version, do: @version

      @spec magic_byte_0() :: non_neg_integer()
      def magic_byte_0, do: @magic_byte_0

      @spec magic_byte_1() :: non_neg_integer()
      def magic_byte_1, do: @magic_byte_1

      @spec magic_bin() :: binary()
      def magic_bin, do: <<@magic_byte_0::8, @magic_byte_1::8>>

      @spec header_size() :: pos_integer()
      def header_size, do: @header_size

      @spec msg_type(atom()) :: non_neg_integer()
      def msg_type(type), do: Map.fetch!(@msg_types, type)

      @spec msg_types() :: %{atom() => non_neg_integer()}
      def msg_types, do: @msg_types

      @spec opcode(atom()) :: non_neg_integer()
      def opcode(name), do: Map.fetch!(@opcodes, name)

      @spec opcodes() :: %{atom() => non_neg_integer()}
      def opcodes, do: @opcodes

      @spec reserved_opcodes() :: %{atom() => non_neg_integer()}
      def reserved_opcodes, do: @reserved_opcodes

      @spec kind_order() :: [atom()]
      def kind_order, do: @kind_order

      @spec kind_to_byte(atom()) :: non_neg_integer()
      def kind_to_byte(kind), do: Map.fetch!(@kind_to_byte, kind)

      @spec byte_to_kind(non_neg_integer()) :: atom() | nil
      def byte_to_kind(byte), do: Map.get(@byte_to_kind, byte)

      @spec kind_to_byte_map() :: %{atom() => non_neg_integer()}
      def kind_to_byte_map, do: @kind_to_byte

      @spec byte_to_kind_map() :: %{non_neg_integer() => atom()}
      def byte_to_kind_map, do: @byte_to_kind

      @spec event_kind_order() :: [atom()]
      def event_kind_order, do: @event_kind_order

      @spec event_kind(atom()) :: non_neg_integer() | nil
      def event_kind(kind), do: Map.get(@event_kind_to_byte, kind)

      @spec event_kind_to_byte_map() :: %{atom() => non_neg_integer()}
      def event_kind_to_byte_map, do: @event_kind_to_byte

      @spec byte_to_event_kind(non_neg_integer()) :: atom() | nil
      def byte_to_event_kind(byte), do: Map.get(@byte_to_event_kind, byte)

      @spec byte_to_event_kind_map() :: %{non_neg_integer() => atom()}
      def byte_to_event_kind_map, do: @byte_to_event_kind

      @spec event_binding_size() :: pos_integer()
      def event_binding_size, do: @event_binding_size

      @spec property_to_tag(atom()) :: non_neg_integer() | nil
      def property_to_tag(prop), do: Map.get(@property_to_tag, prop)

      @spec tag_to_property(non_neg_integer()) :: atom() | nil
      def tag_to_property(tag), do: Map.get(@tag_to_property, tag)

      @spec property_to_tag_map() :: %{atom() => non_neg_integer()}
      def property_to_tag_map, do: @property_to_tag

      @spec tag_to_property_map() :: %{non_neg_integer() => atom()}
      def tag_to_property_map, do: @tag_to_property

      @spec property_type(non_neg_integer()) :: String.t() | nil
      def property_type(tag), do: Map.get(@property_types, tag)

      @spec property_types() :: %{non_neg_integer() => String.t()}
      def property_types, do: @property_types

      @spec scalar_markers() :: %{atom() => non_neg_integer()}
      def scalar_markers, do: @scalar_markers

      @spec scalar_marker(atom()) :: non_neg_integer() | nil
      def scalar_marker(type), do: Map.get(@scalar_markers, type)

      @spec scalar_type(non_neg_integer()) :: atom() | nil
      def scalar_type(marker), do: Map.get(@scalar_marker_to_type, marker)

      @spec scalar_marker_to_type_map() :: %{non_neg_integer() => atom()}
      def scalar_marker_to_type_map, do: @scalar_marker_to_type

      @spec property_aliases() :: %{atom() => non_neg_integer()}
      def property_aliases, do: @property_aliases

      @spec field_mask_bit(atom()) :: non_neg_integer()
      def field_mask_bit(prop), do: Map.get(@field_mask_bits, prop, 0)

      @spec field_mask_bits() :: %{atom() => non_neg_integer()}
      def field_mask_bits, do: @field_mask_bits

      @spec enum_values(non_neg_integer()) :: %{atom() => non_neg_integer()}
      def enum_values(tag), do: Map.get(@enum_values, tag, %{})

      @spec limits() :: %{atom() => non_neg_integer()}
      def limits, do: @limits

      @spec layout_hash_options() :: %{atom() => term()}
      def layout_hash_options, do: @layout_hash_options
    end
    """

    (source |> Code.format_string!() |> IO.iodata_to_binary()) <> "\n"
  end

  @doc "Generate only the Rust protocol constants source."
  @spec rust_source(Schema.t()) :: binary()
  def rust_source(schema) do
    kinds = schema["node_kinds"]
    tags = schema["property_tags"]
    event_kinds = schema["event_kinds"]

    lines = [
      "// Generated from priv/protocol/v#{schema["version"]}.json by mix dala.protocol.gen.",
      "// Do not edit by hand.",
      "#![allow(dead_code)]",
      "",
      "pub const VERSION: u16 = #{schema["version"]};",
      "pub const MAGIC_BYTE_0: u8 = #{hex_byte(Enum.at(schema["magic"], 0))};",
      "pub const MAGIC_BYTE_1: u8 = #{hex_byte(Enum.at(schema["magic"], 1))};",
      "pub const HEADER_SIZE: usize = #{schema["header"]["size_bytes"]};",
      ""
    ]

    lines =
      lines ++
        for {name, value} <- schema["msg_types"] do
          "pub const MSG_TYPE_#{String.upcase(name)}: u8 = #{value};"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for {name, value} <- schema["opcodes"] do
          "pub const OP_#{String.upcase(name)}: u8 = #{hex_byte(value)};"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for {name, value} <- schema["reserved_opcodes"] do
          "pub const OP_#{String.upcase(name)}: u8 = #{hex_byte(value)};"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for kind <- kinds do
          "pub const NODE_#{String.upcase(kind["name"])}: u8 = #{kind["id"]};"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for tag <- tags do
          "pub const FIELD_#{String.upcase(tag["name"])}: u8 = #{tag["tag"]};"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for kind <- event_kinds do
          "pub const EVENT_#{String.upcase(kind["name"])}: u8 = #{kind["id"]};"
        end

    lines = lines ++ ["", "pub const EVENT_BINDING_SIZE: usize = 9;", ""]

    lines =
      lines ++
        for tag <- tags, tag["type"] == "enum8", {name, value} <- tag["values"] do
          "pub const ENUM_#{String.upcase(tag["name"])}_#{String.upcase(name)}: u8 = #{value};"
        end

    scalar_markers = sorted_scalar_markers(schema)

    lines = lines ++ [""]

    lines =
      lines ++
        for {name, marker} <- scalar_markers do
          "pub const SCALAR_MARKER_#{String.upcase(name)}: u8 = #{hex_byte(marker)};"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for {name, value} <- schema["limits"] do
          "pub const #{String.upcase(String.replace(name, "max_", "MAX_"))}: usize = #{value};"
        end

    lines =
      lines ++ ["", "pub fn kind_name(byte: u8) -> Option<&'static str> {", "    match byte {"]

    lines =
      lines ++
        for kind <- Enum.sort_by(kinds, & &1["id"]) do
          "        #{kind["id"]} => Some(\"#{kind["name"]}\"),"
        end

    lines =
      lines ++
        [
          "        _ => None,",
          "    }",
          "}",
          "",
          "pub fn event_kind_name(kind: u8) -> Option<&'static str> {",
          "    match kind {"
        ]

    lines =
      lines ++
        for kind <- Enum.sort_by(event_kinds, & &1["id"]) do
          "        #{kind["id"]} => Some(\"#{kind["name"]}\"),"
        end

    lines =
      lines ++
        [
          "        _ => None,",
          "    }",
          "}",
          "",
          "pub fn event_kind_id(name: &str) -> Option<u8> {",
          "    match name {"
        ]

    lines =
      lines ++
        for kind <- event_kinds do
          "        \"#{kind["name"]}\" => Some(#{kind["id"]}),"
        end

    lines =
      lines ++
        [
          "        _ => None,",
          "    }",
          "}",
          "",
          "pub fn field_name(tag: u8) -> Option<&'static str> {",
          "    match tag {"
        ]

    lines =
      lines ++
        for tag <- tags do
          "        #{tag["tag"]} => Some(\"#{tag["name"]}\"),"
        end

    lines =
      lines ++
        [
          "        _ => None,",
          "    }",
          "}",
          "",
          "pub fn field_tag(name: &str) -> Option<u8> {",
          "    match name {"
        ]

    lines =
      lines ++
        for tag <- tags do
          "        \"#{tag["name"]}\" => Some(#{tag["tag"]}),"
        end

    lines = lines ++ ["        _ => None,", "    }", "}", ""]

    lines =
      lines ++
        [
          "pub fn scalar_type_name(marker: u8) -> Option<&'static str> {",
          "    match marker {"
        ]

    lines =
      lines ++
        for {name, marker} <- scalar_markers do
          "        #{hex_byte(marker)} => Some(\"#{name}\"),"
        end

    lines =
      lines ++
        [
          "        _ => None,",
          "    }",
          "}",
          "",
          "pub fn scalar_marker_for(name: &str) -> Option<u8> {",
          "    match name {"
        ]

    lines =
      lines ++
        for {name, marker} <- scalar_markers do
          "        \"#{name}\" => Some(#{hex_byte(marker)}),"
        end

    lines = lines ++ ["        _ => None,", "    }", "}", ""]

    Enum.join(lines, "\n")
  end

  @doc "Generate only the Objective-C protocol constants header."
  @spec objc_source(Schema.t()) :: binary()
  def objc_source(schema) do
    kinds = schema["node_kinds"]
    tags = schema["property_tags"]
    event_kinds = schema["event_kinds"]

    lines = [
      "// Generated from priv/protocol/v#{schema["version"]}.json by mix dala.protocol.gen.",
      "// Do not edit by hand.",
      "#ifndef DALA_PROTOCOL_H",
      "#define DALA_PROTOCOL_H",
      "#include <stdint.h>",
      "",
      "#define DALA_PROTOCOL_VERSION #{schema["version"]}",
      "#define DALA_PROTOCOL_MAGIC_0 #{hex_byte(Enum.at(schema["magic"], 0))}",
      "#define DALA_PROTOCOL_MAGIC_1 #{hex_byte(Enum.at(schema["magic"], 1))}",
      "#define DALA_PROTOCOL_HEADER_SIZE #{schema["header"]["size_bytes"]}",
      ""
    ]

    lines =
      lines ++
        for {name, value} <- schema["msg_types"] do
          "#define DALA_MSG_TYPE_#{String.upcase(name)} #{value}"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for {name, value} <- schema["opcodes"] do
          "#define DALA_OP_#{String.upcase(name)} #{hex_byte(value)}"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for kind <- kinds do
          "#define DALA_KIND_#{String.upcase(kind["name"])} #{kind["id"]}"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for tag <- tags do
          "#define DALA_FIELD_#{String.upcase(tag["name"])} #{tag["tag"]}"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for kind <- event_kinds do
          "#define DALA_EVENT_#{String.upcase(kind["name"])} #{kind["id"]}"
        end

    lines = lines ++ ["", "#define DALA_EVENT_BINDING_SIZE 9", ""]

    scalar_markers = sorted_scalar_markers(schema)

    lines =
      lines ++
        for {name, marker} <- scalar_markers do
          "#define DALA_SCALAR_MARKER_#{String.upcase(name)} #{hex_byte(marker)}"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for {name, value} <- schema["limits"] do
          "#define DALA_#{String.upcase(String.replace(name, "max_", "MAX_"))} #{value}"
        end

    lines =
      lines ++
        [
          "",
          "static inline const char *DalaNodeKindName(uint8_t kind) {",
          "    switch (kind) {"
        ]

    lines =
      lines ++
        Enum.map(kinds, fn kind ->
          "        case #{kind["id"]}: return \"#{kind["name"]}\";"
        end)

    lines = lines ++ ["        default: return \"unknown\";", "    }", "}", ""]

    lines =
      lines ++
        [
          "static inline const char *DalaEventKindName(uint8_t eventKind) {",
          "    switch (eventKind) {"
        ]

    lines =
      lines ++
        Enum.map(event_kinds, fn kind ->
          "        case #{kind["id"]}: return \"#{kind["name"]}\";"
        end)

    lines =
      lines ++
        [
          "        default: return \"unknown\";",
          "    }",
          "}",
          "",
          "static inline const char *DalaFieldName(uint8_t tag) {",
          "    switch (tag) {"
        ]

    lines =
      lines ++
        Enum.map(tags, fn tag ->
          "        case #{tag["tag"]}: return \"#{tag["name"]}\";"
        end)

    lines =
      lines ++
        [
          "        default: return \"\";",
          "    }",
          "}",
          "",
          "static inline const char *DalaScalarTypeName(uint8_t marker) {",
          "    switch (marker) {"
        ]

    lines =
      lines ++
        for {name, marker} <- scalar_markers do
          "        case #{hex_byte(marker)}: return \"#{name}\";"
        end

    lines =
      lines ++
        [
          "        default: return \"unknown\";",
          "    }",
          "}",
          "",
          "#endif /* DALA_PROTOCOL_H */",
          ""
        ]

    Enum.join(lines, "\n")
  end

  @doc "Generate only the Java protocol constants class."
  @spec java_source(Schema.t()) :: binary()
  def java_source(schema) do
    kinds = Enum.sort_by(schema["node_kinds"], & &1["id"])
    tags = schema["property_tags"]
    event_kinds = Enum.sort_by(schema["event_kinds"], & &1["id"])

    lines = [
      "// Generated from priv/protocol/v#{schema["version"]}.json by mix dala.protocol.gen.",
      "// Do not edit by hand.",
      "package com.example.dala;",
      "",
      "public final class DalaProtocol {",
      "    private DalaProtocol() {}",
      "",
      "    public static final int VERSION = #{schema["version"]};",
      "    public static final int MAGIC_0 = #{hex_byte(Enum.at(schema["magic"], 0))};",
      "    public static final int MAGIC_1 = #{hex_byte(Enum.at(schema["magic"], 1))};",
      "    public static final int HEADER_SIZE = #{schema["header"]["size_bytes"]};",
      ""
    ]

    lines =
      lines ++
        for {name, value} <- schema["msg_types"] do
          "    public static final int MSG_TYPE_#{String.upcase(name)} = #{value};"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for {name, value} <- schema["opcodes"] do
          "    public static final int OP_#{String.upcase(name)} = #{hex_byte(value)};"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for kind <- kinds do
          "    public static final int KIND_#{String.upcase(kind["name"])} = #{kind["id"]};"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for tag <- tags do
          "    public static final int FIELD_#{String.upcase(tag["name"])} = #{tag["tag"]};"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for kind <- event_kinds do
          "    public static final int EVENT_#{String.upcase(kind["name"])} = #{kind["id"]};"
        end

    lines = lines ++ ["    public static final int EVENT_BINDING_SIZE = 9;", ""]

    scalar_markers = sorted_scalar_markers(schema)

    lines =
      lines ++
        for {name, marker} <- scalar_markers do
          "    public static final int SCALAR_MARKER_#{String.upcase(name)} = #{hex_byte(marker)};"
        end

    lines = lines ++ [""]

    lines =
      lines ++
        for {name, value} <- schema["limits"] do
          "    public static final int #{String.upcase(String.replace(name, "max_", "MAX_"))} = #{value};"
        end

    lines =
      lines ++
        [
          "",
          "    public static String kindName(int kind) {",
          "        switch (kind) {"
        ]

    lines =
      lines ++
        Enum.map(kinds, fn kind ->
          "            case #{kind["id"]}: return \"#{kind["name"]}\";"
        end)

    lines =
      lines ++
        [
          "            default: return null;",
          "        }",
          "    }",
          "",
          "    public static String eventKindName(int eventKind) {",
          "        switch (eventKind) {"
        ]

    lines =
      lines ++
        Enum.map(event_kinds, fn kind ->
          "            case #{kind["id"]}: return \"#{kind["name"]}\";"
        end)

    lines =
      lines ++
        [
          "            default: return null;",
          "        }",
          "    }",
          "",
          "    public static String fieldName(int tag) {",
          "        switch (tag) {"
        ]

    lines =
      lines ++
        for tag <- tags do
          "            case #{tag["tag"]}: return \"#{tag["name"]}\";"
        end

    lines =
      lines ++
        [
          "            default: return null;",
          "        }",
          "    }",
          "",
          "    public static String scalarTypeName(int marker) {",
          "        switch (marker) {"
        ]

    lines =
      lines ++
        for {name, marker} <- scalar_markers do
          "            case #{hex_byte(marker)}: return \"#{name}\";"
        end

    lines =
      lines ++
        [
          "            default: return null;",
          "        }",
          "    }",
          "",
          "    public static int scalarMarkerFor(String type) {",
          "        if (type == null) return 0;",
          "        switch (type) {"
        ]

    lines =
      lines ++
        for {name, marker} <- scalar_markers do
          "            case \"#{name}\": return #{hex_byte(marker)};"
        end

    lines =
      lines ++
        [
          "            default: return 0;",
          "        }",
          "    }",
          "}",
          ""
        ]

    Enum.join(lines, "\n")
  end

  defp literal(value) when is_map(value) do
    entries =
      value
      |> Enum.map(fn {k, v} -> {literal(k), literal(v)} end)
      |> Enum.sort_by(&elem(&1, 0))

    "%{" <> Enum.map_join(entries, ", ", fn {k, v} -> "#{k} => #{v}" end) <> "}"
  end

  defp literal(value) when is_list(value) do
    "[" <> Enum.map_join(value, ", ", &literal/1) <> "]"
  end

  defp literal(value) when is_tuple(value) do
    "{" <> Enum.map_join(Tuple.to_list(value), ", ", &literal/1) <> "}"
  end

  defp literal(value), do: inspect(value)

  defp atoms_map(map) do
    Map.new(map, fn {k, v} -> {String.to_atom(to_string(k)), v} end)
  end

  defp sorted_scalar_markers(schema) do
    schema
    |> Schema.scalar_markers()
    |> Enum.sort_by(fn {_name, marker} -> marker end)
  end

  defp layout_hash_options(layout_hash) do
    %{
      algorithm: layout_hash["algorithm"],
      offset_basis: String.to_integer(layout_hash["offset_basis"]),
      prime: String.to_integer(layout_hash["prime"]),
      fields: Enum.map(layout_hash["fields"], &String.to_atom(String.split(&1, ":") |> hd())),
      enum_defaults: atoms_map(layout_hash["enum_defaults"])
    }
  end

  defp hex_byte(n) when n < 16, do: "0x0" <> Integer.to_string(n, 16)
  defp hex_byte(n), do: "0x" <> String.upcase(Integer.to_string(n, 16))
end

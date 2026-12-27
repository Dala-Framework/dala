defmodule Dala.Protocol.GeneratorTest do
  use ExUnit.Case, async: true

  alias Dala.Protocol.Generator
  alias Dala.Protocol.Schema

  test "checked-in generated files match the schema" do
    assert Generator.stale_files() == []
  end

  test "generation is deterministic across runs" do
    schema = Schema.load!()
    assert Generator.generate(schema) == Generator.generate(schema)
  end

  test "stale file detection reports a manually edited generated file" do
    tmp_root =
      Path.join(System.tmp_dir!(), "dala-protocol-gen-#{System.unique_integer([:positive])}")

    File.mkdir_p!(Path.join(tmp_root, "priv/protocol"))
    File.cp!(Schema.schema_path(), Schema.schema_path(tmp_root))

    Generator.write!(tmp_root)
    assert Generator.stale_files(tmp_root) == []

    edited = Path.join(tmp_root, "native/dala_nif/src/protocol_generated.rs")
    File.write!(edited, File.read!(edited) <> "\n// manual edit\n")
    assert Generator.stale_files(tmp_root) == ["native/dala_nif/src/protocol_generated.rs"]

    File.rm_rf!(tmp_root)
  end
end

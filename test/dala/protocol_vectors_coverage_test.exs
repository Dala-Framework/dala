defmodule Dala.ProtocolVectorsCoverageTest do
  use ExUnit.Case, async: true

  alias Dala.Protocol.Vectors

  test "write! writes golden vectors and load_all reads them back" do
    root = Path.join(System.tmp_dir!(), "dala_vectors_test_#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)

    try do
      assert Vectors.dir(root) == Path.join(root, "priv/protocol/vectors")

      paths = Vectors.write!(root)
      assert is_list(paths)
      assert Enum.any?(paths, &String.ends_with?(&1, "full_tree_deep_wide_v5.bin"))
      assert Enum.any?(paths, &String.ends_with?(&1, "full_tree_scalar_values_v5.bin"))
      assert Enum.any?(paths, &String.ends_with?(&1, "patch_ops_v5.bin"))
      assert Enum.any?(paths, &String.ends_with?(&1, "patch_scalar_v5.bin"))
      assert Enum.any?(paths, &String.ends_with?(&1, "malformed_truncated_v5.bin"))
      assert Enum.any?(paths, &String.ends_with?(&1, "malformed_scalar_marker_v5.bin"))
      assert Enum.all?(paths, &File.exists?/1)

      loaded = Vectors.load_all(root)
      assert length(loaded) == 21

      assert Enum.all?(
               loaded,
               &(is_binary(&1.binary) and is_map(&1.expected) and is_binary(&1.name))
             )

      deep = Enum.find(loaded, &(&1.name == "full_tree_deep_wide_v5.bin"))
      assert deep.expected["type"] == "column" or is_map(deep.expected)
      assert byte_size(deep.binary) > 0
    after
      File.rm_rf!(root)
    end
  end

  test "write! is idempotent across repeated runs" do
    root = Path.join(System.tmp_dir!(), "dala_vectors_idem_#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)

    try do
      Vectors.write!(root)
      first = snapshot(Vectors.dir(root))
      Vectors.write!(root)
      second = snapshot(Vectors.dir(root))
      assert second == first
    after
      File.rm_rf!(root)
    end
  end

  defp snapshot(dir) do
    dir
    |> Path.join("*")
    |> Path.wildcard()
    |> Enum.sort()
    |> Map.new(&{Path.basename(&1), File.read!(&1)})
  end
end

defmodule Dala.ReleasePackagingTest do
  use ExUnit.Case, async: true

  @root Path.expand("../..", __DIR__)
  @dev_only_prefixes [[:Phoenix], [:Credo], [:ExDoc], [:Dialyxir]]

  test "package excludes dev-only paths" do
    package = Mix.Project.config()[:package]
    patterns = package[:exclude_patterns] || []
    files = package[:files] || []

    assert "lib/dala_preview/**" in patterns
    assert "dev_tools/**" in patterns

    refute Enum.any?(files, fn path ->
             path in ["dev_tools", "lib/dala_preview"] or
               String.starts_with?(path, "dev_tools/") or
               String.starts_with?(path, "lib/dala_preview/")
           end)
  end

  test "packaged lib modules do not reference dev-only dependencies" do
    refute File.exists?(Path.join(@root, "lib/dala_preview"))

    offending =
      @root
      |> packaged_lib_files()
      |> Enum.flat_map(fn path ->
        refs = path |> File.read!() |> dev_only_refs()

        if refs == [] do
          []
        else
          [{Path.relative_to(path, @root), refs}]
        end
      end)

    assert offending == [],
           "Packaged lib modules reference dev/test-only dependencies: #{inspect(offending)}"
  end

  test "scanner detects dev-only module references and ignores comments" do
    assert dev_only_refs("defmodule X do\n  use Phoenix.LiveView\nend") == ["Phoenix.LiveView"]
    assert dev_only_refs("defmodule X do\n  import Credo.Check\nend") == ["Credo.Check"]
    assert dev_only_refs("# Phoenix.LiveView is only mentioned in a comment\n") == []
  end

  defp packaged_lib_files(root) do
    Path.wildcard(Path.join(root, "lib/**/*.ex"))
  end

  defp dev_only_refs(source) do
    source
    |> Code.string_to_quoted!(columns: true)
    |> Macro.prewalk(MapSet.new(), fn
      {:__aliases__, _, parts} = node, acc when is_list(parts) ->
        if dev_only_alias?(parts) do
          {node, MapSet.put(acc, Enum.map_join(parts, ".", &to_string/1))}
        else
          {node, acc}
        end

      node, acc ->
        {node, acc}
    end)
    |> elem(1)
    |> Enum.sort()
  end

  defp dev_only_alias?(parts) do
    Enum.any?(@dev_only_prefixes, fn prefix ->
      List.starts_with?(parts, prefix)
    end)
  end
end

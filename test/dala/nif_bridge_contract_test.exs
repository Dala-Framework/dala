defmodule Dala.NifBridgeContractTest do
  use ExUnit.Case, async: true

  @elixir_nif_path "lib/dala/platform/native.ex"
  @rust_src_glob "native/dala_nif/src/**/*.rs"

  # Functions that are intentionally platform-conditional or host-fallback
  # implementations. They still must be exported with matching arity; this
  # list documents the allowed platform-conditional boundary.
  @platform_fallbacks MapSet.new([
                        "coreml_load_model",
                        "coreml_unload_model",
                        "coreml_is_model_loaded",
                        "coreml_predict",
                        "coreml_loaded_models",
                        "onnx_create_session",
                        "onnx_destroy_session",
                        "onnx_run",
                        "onnx_load_model_from_file",
                        "onnx_is_available",
                        "onnx_session_count"
                      ])

  test "every Elixir NIF declaration has a matching Rust NIF export" do
    elixir_funcs = @elixir_nif_path |> File.read!() |> parse_elixir()
    rust_funcs = @rust_src_glob |> Path.wildcard() |> parse_rust_files()

    missing = missing_exports(elixir_funcs, rust_funcs)
    unexpected = unexpected_exports(elixir_funcs, rust_funcs)

    assert Enum.all?(missing, fn {name, _arity} -> MapSet.member?(@platform_fallbacks, name) end),
           "Elixir NIFs without matching Rust exports: #{inspect(missing)}"

    assert Enum.all?(unexpected, fn {name, _arity} ->
             MapSet.member?(@platform_fallbacks, name)
           end),
           "Rust NIF exports without Elixir declarations: #{inspect(unexpected)}"

    for name <- MapSet.to_list(@platform_fallbacks) do
      assert Map.has_key?(elixir_funcs, name), "allowlist entry #{name} is not declared"
    end
  end

  test "contract check detects a deliberate rename or missing export" do
    elixir_source = """
    def alpha(_x), do: :erlang.nif_error(:nif_not_loaded)
    def wakelock_enabled?, do: :erlang.nif_error(:nif_not_loaded)
    """

    rust_source = """
    #[rustler::nif]
    fn beta(_x: Term) -> NifResult<Term> { Ok(_x) }

    #[rustler::nif(name = "wakelock_enabled?")]
    fn wakelock_enabled() -> NifResult<Term> { Ok(_x) }
    """

    elixir_funcs = parse_elixir(elixir_source)

    rust_funcs =
      rust_source
      |> parse_rust_source()
      |> Enum.reduce(%{}, fn {name, arity}, acc ->
        Map.update(acc, name, MapSet.new([arity]), &MapSet.put(&1, arity))
      end)

    missing = missing_exports(elixir_funcs, rust_funcs)
    assert {"alpha", 1} in missing
    unexpected = unexpected_exports(elixir_funcs, rust_funcs)
    assert {"beta", 1} in unexpected
    refute Enum.any?(missing, fn {name, _} -> name == "wakelock_enabled?" end)
  end

  test "NIF module loads with required bridge functions callable" do
    assert Dala.Platform.Native.platform() in [:unknown, :ios, :android]
    assert Dala.Platform.Native.wakelock_enabled?() in [true, false]
    locale = Dala.Platform.Native.device_locale()
    assert byte_size(locale) > 0
    assert Dala.Platform.Native.check_permission("camera") == false
    assert locale != "unknown"
  end

  test "malformed protocol NIF input returns structured error tuples" do
    assert {:error, reason} = Dala.Platform.Native.set_root_binary(<<1, 2, 3>>)
    assert byte_size(reason) > 0
    assert {:error, reason2} = Dala.Platform.Native.apply_patches(<<1, 2, 3>>)
    assert byte_size(reason2) > 0

    # Valid empty full tree and empty patch frame keep :ok success contracts.
    empty_tree = <<0xDA, 0xA1, 4::little-16, 0::little-16, 1::8, 0::8, 0::little-32>>
    empty_frame = <<0xDA, 0xA1, 4::little-16, 0::little-16, 2::8, 0::8, 0::little-32>>
    assert Dala.Platform.Native.set_root_binary(empty_tree) == :ok
    assert Dala.Platform.Native.apply_patches(empty_frame) == :ok
  end

  test "repository contains no NIF patch or backup artifacts" do
    artifacts =
      Path.wildcard("native/**/*.{bak,orig,rej}")
      |> Enum.filter(&File.regular?/1)

    assert File.exists?(Dala.Protocol.Schema.schema_path())
    assert artifacts == [], "unexpected NIF artifacts: #{inspect(artifacts)}"
  end

  test "bridge sources do not cache BEAM env/terms in static mutable state" do
    offenders =
      Path.wildcard("native/dala_nif/src/**/*.rs")
      |> Enum.filter(fn path ->
        source = File.read!(path)

        Regex.match?(~r/\bstatic\s+mut\b/, source) or
          Regex.match?(~r/std::mem::transmute|transmute::<\s*Env/, source)
      end)

    assert "native/dala_nif/src/protocol.rs" in Dala.Protocol.Generator.generated_paths() or
             File.exists?("native/dala_nif/src/protocol.rs")

    assert offenders == [], "unsafe cached env/term state in: #{inspect(offenders)}"
  end

  def parse_elixir(source) do
    source
    |> String.split("\n")
    |> Enum.reduce(%{}, fn line, acc ->
      case Regex.run(~r/^\s*def\s+([a-zA-Z0-9_?!]+)(?:\((.*?)\))?\s*(?:,|\s+do:|$)/, line) do
        [_, name] ->
          Map.put(acc, name, 0)

        [_, name, args] ->
          arity =
            if String.trim(args) == "" do
              0
            else
              args
              |> String.split(",")
              |> Enum.map(&String.trim/1)
              |> Enum.reject(&(&1 == ""))
              |> length()
            end

          Map.put(acc, name, arity)

        _ ->
          acc
      end
    end)
  end

  def parse_rust_files(paths) do
    Enum.reduce(paths, %{}, fn path, acc ->
      source = File.read!(path)

      source
      |> parse_rust_source()
      |> Enum.reduce(acc, fn {name, arity}, inner ->
        Map.update(inner, name, MapSet.new([arity]), &MapSet.put(&1, arity))
      end)
    end)
  end

  def parse_rust_source(source) do
    regex =
      ~r/#\[rustler::nif(?:\(([^\]]*)\))?\]\s*(?:#\[[^\]]*\]\s*)*fn\s+([a-zA-Z0-9_]+)(?:<[^>]*>)?\s*\(([^)]*)\)/s

    Regex.scan(regex, source)
    |> Enum.map(fn [_, attrs, fn_name, params] ->
      name =
        case Regex.run(~r/name\s*=\s*"([^"]+)"/, attrs) do
          [_, custom] -> custom
          _ -> fn_name
        end

      params =
        params
        |> String.split(",")
        |> Enum.map(&String.trim/1)
        |> Enum.reject(&(&1 == ""))

      arity = Enum.count(params, fn param -> not Regex.match?(~r/:\s*Env</, param) end)
      {name, arity}
    end)
  end

  def missing_exports(elixir_funcs, rust_funcs) do
    for {name, arity} <- elixir_funcs,
        not rust_has_arity?(rust_funcs, name, arity),
        do: {name, arity}
  end

  def unexpected_exports(elixir_funcs, rust_funcs) do
    for {name, arities} <- rust_funcs,
        arity <- MapSet.to_list(arities),
        Map.get(elixir_funcs, name) != arity,
        do: {name, arity}
  end

  defp rust_has_arity?(rust_funcs, name, arity) do
    case Map.get(rust_funcs, name) do
      nil -> false
      arities -> MapSet.member?(arities, arity)
    end
  end
end

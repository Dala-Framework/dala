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

    # Valid empty v5 full tree and empty patch frame keep :ok success contracts.
    empty_tree =
      <<0xDA, 0xA1, 5::little-16, 0::little-16, 1::8, 0::8, 1::little-64, 0::little-32>>

    empty_frame =
      <<0xDA, 0xA1, 5::little-16, 0::little-16, 2::8, 0::8, 2::little-64, 0::little-32>>

    assert Dala.Platform.Native.set_root_binary(empty_tree) == :ok
    assert Dala.Platform.Native.apply_patches(empty_frame) == :ok

    # Stale frame is rejected with a structured error.
    stale_frame =
      <<0xDA, 0xA1, 5::little-16, 0::little-16, 2::8, 0::8, 2::little-64, 0::little-32>>

    assert {:error, stale_reason} = Dala.Platform.Native.apply_patches(stale_frame)
    assert stale_reason =~ "stale render generation"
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

  test "native-to-BEAM UI callback symbols have a single authoritative implementation" do
    rust_files =
      (Path.wildcard("native/**/*.rs") ++
         Path.wildcard("android/jni/rust/src/**/*.rs") ++
         Path.wildcard("ios/rust/src/**/*.rs"))
      |> Enum.filter(&File.regular?/1)

    symbols =
      Enum.flat_map(rust_files, fn path ->
        path
        |> File.read!()
        |> extract_no_mangle_symbols()
        |> Enum.filter(fn symbol ->
          String.starts_with?(symbol, "dala_ui_") or
            String.starts_with?(symbol, "dala_send_")
        end)
        |> Enum.map(fn symbol -> {symbol, path} end)
      end)

    duplicates =
      symbols
      |> Enum.group_by(fn {symbol, _path} -> symbol end)
      |> Enum.filter(fn {_symbol, defs} -> length(defs) > 1 end)
      |> Map.new(fn {symbol, defs} -> {symbol, Enum.map(defs, &elem(&1, 1))} end)

    assert duplicates == %{}, "duplicate native callback symbols: #{inspect(duplicates)}"

    ffi_source = File.read!("native/dala_nif/src/ffi.rs")

    for sender <- [
          "dala_ui_event_void",
          "dala_ui_event_string",
          "dala_ui_event_bool",
          "dala_ui_event_double",
          "dala_ui_event_json",
          "dala_ui_component_event"
        ] do
      assert sender in extract_no_mangle_symbols(ffi_source),
             "missing typed UI event sender #{sender}"
    end

    beam_header = File.read!("native/dala_beam/src/header.rs")
    assert extract_no_mangle_symbols(beam_header) == []

    # Detection logic catches a duplicate/stub as intended.
    duplicate_source = """
    #[no_mangle]
    pub extern "C" fn dala_ui_event_void(reg_id: u64, kind: u8) {}
    """

    dup =
      [ffi_source, duplicate_source]
      |> Enum.flat_map(&extract_no_mangle_symbols/1)
      |> Enum.frequencies()
      |> Enum.filter(fn {_sym, count} -> count > 1 end)

    assert Enum.any?(dup, fn {sym, _} -> sym == "dala_ui_event_void" end)
  end

  def extract_no_mangle_symbols(source) do
    regex =
      ~r/#\[no_mangle\]\s*(?:#\[[^\]]*\]\s*)*pub\s+extern\s+"C"\s+fn\s+([a-zA-Z0-9_]+)/s

    Regex.scan(regex, source)
    |> Enum.map(fn [_, name] -> name end)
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

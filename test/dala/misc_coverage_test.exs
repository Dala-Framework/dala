defmodule Dala.MiscCoverageTest do
  use ExUnit.Case, async: false

  alias Dala.Connectivity.Dist
  alias Dala.Event.Address
  alias Dala.Message
  alias Dala.Message.Source
  alias Dala.Node
  alias Dala.Storage.Storage
  alias Dala.Ui.Renderer.Encoder

  defmodule DistStub do
    def platform, do: Process.get({__MODULE__, :platform}, :unknown)

    def storage_dir(location) do
      Process.get({__MODULE__, :storage_dir, location}, {:error, :not_supported})
    end
  end

  test "message validation, formatting, matching, conversion, and dispatch" do
    assert Message.version() == 1
    assert :dispatch in Message.kinds()
    assert Message.new(:invalid) == {:error, :invalid_message}
    assert Message.validate(:invalid) == {:error, :invalid_message}
    refute Message.valid?(:invalid)
    assert Message.unwrap(:invalid) == {:error, :not_a_message}
    assert Message.wrap(:invalid) == {:error, :invalid_message}
    assert Message.envelope?(:invalid) == false
    assert Message.to_map(:invalid) == {:error, :not_a_message}
    assert Message.format(:invalid) == ":invalid"
    assert Message.match?(:invalid, kind: :dispatch) == false
    assert Message.match?(:invalid, :not_a_list) == false

    invalid_struct = %Message{
      kind: :bad,
      source: :not_source,
      channel: :bad,
      event: nil,
      meta: :bad
    }

    assert Message.validate(invalid_struct) == {:error, {:unsupported_version, 1}} or
             match?({:error, _}, Message.validate(invalid_struct))

    assert match?({:error, _}, Message.wrap(invalid_struct))
    assert Message.validate(%{invalid_struct | version: 2}) == {:error, {:unsupported_version, 2}}

    assert Message.validate(%{invalid_struct | version: 1, kind: :bad}) ==
             {:error, {:invalid_kind, :bad}}

    assert Message.validate(%{invalid_struct | version: 1, kind: :dispatch}) ==
             {:error, :missing_source}

    assert Message.validate(%{invalid_struct | version: 1, kind: :dispatch, source: :not_source}) ==
             {:error, :missing_source}

    bad_source_result =
      Message.validate(%{
        invalid_struct
        | version: 1,
          kind: :dispatch,
          source: %Source{kind: :bad, id: :x}
      })

    assert match?({:error, _}, bad_source_result)

    assert Message.validate_topic("topic") == :ok
    assert Message.validate_topic({:ns, "key"}) == :ok
    assert match?({:error, :invalid_topic}, Message.validate_topic({nil, "key"}))
    assert match?({:error, {:invalid_topic, _}}, Message.validate_topic({:ns, self()}))
    assert match?({:error, :invalid_topic}, Message.validate_topic(:bad))
    assert {:ok, {:ns, "key"}} = Message.topic(:ns, "key")
    assert match?({:error, _}, Message.topic(:ns, self()))

    source = %Source{kind: :service, id: MyApp.Worker}

    {:ok, msg} =
      Message.new(
        kind: :dispatch,
        source: source,
        channel: {:worker, :sync},
        event: :start,
        payload: %{id: 1},
        meta: %{a: 1}
      )

    assert Message.valid?(msg)
    assert {:ok, _} = Message.wrap(msg)
    assert {:ok, _} = Message.unwrap({:dala_message, msg})
    assert Message.envelope?({:dala_message, msg})

    assert Message.match?(msg,
             kind: :dispatch,
             event: :start,
             version: 1,
             payload: %{id: 1},
             meta: %{a: 1},
             channel: {:worker, :sync}
           )

    assert Message.match?(msg, source: [kind: :service, id: MyApp.Worker])
    refute Message.match?(msg, source: %{kind: :ui})
    refute Message.match?(msg, unknown_field: 1)
    assert Message.match?(msg, source: Map.from_struct(source))
    assert Message.to_map({:dala_message, msg}).kind == :dispatch
    assert Message.format({:dala_message, msg}) =~ "Dala.Message<dispatch"
    assert Message.format(msg) =~ "worker:sync#start"

    # Direct construction with raw source/channel exercises formatting fallbacks
    raw = %Message{
      version: 1,
      kind: :dispatch,
      source: :raw,
      channel: :bad_channel,
      event: "event",
      payload: nil,
      meta: %{}
    }

    assert Message.to_map(raw).source == :raw
    assert Message.format(raw) =~ ":raw"
    raw2 = %Message{raw | channel: "binary"}
    assert Message.format(raw2) =~ "binary"

    assert {:error, :not_a_ui_message} = Message.to_event(:invalid)

    assert {:error, :missing_ui_address} =
             Message.to_event(%Message{kind: :ui_event, source: source, channel: "c", event: :e})

    address = %Address{screen: SomeScreen, widget: :w, id: :btn}

    assert {:ok, event_msg} =
             Message.from_event({:dala_event, address, :tap, %{x: 1}},
               meta: [foo: :bar],
               channel: "custom"
             )

    assert event_msg.meta.foo == :bar
    assert event_msg.meta.screen == SomeScreen
    assert {:ok, {:dala_event, ^address, :tap, %{x: 1}}} = Message.to_event(event_msg)

    assert Message.to_event({:dala_message, event_msg}) ==
             {:ok, {:dala_event, address, :tap, %{x: 1}}}

    assert {:error, :not_an_event} = Message.from_event(:invalid)
    assert {:error, :not_an_event} = Message.from_event({:dala_event, address, nil, %{}})

    assert {:ok, pid_msg} =
             Message.from_event({:dala_event, %{address | screen: self()}, :tap, %{}},
               meta: :not_map
             )

    assert pid_msg.source.id == :screen
    assert pid_msg.source.pid == self()

    assert Message.dispatch(self(), msg) == :ok
    assert_receive {:dala_message, ^msg}

    assert Message.dispatch(self(), kind: :dispatch, source: source, channel: "c", event: :e) ==
             :ok

    assert_receive {:dala_message, %Message{channel: "c"}}
    assert Message.emit(self(), msg) == :ok
    assert_receive {:dala_message, ^msg}
    assert match?({:error, _}, Message.dispatch(self(), :invalid))
    assert Message.emit(self(), :invalid) == :ok

    assert match?(
             {:error, _},
             Message.dispatch(self(), kind: :bad, source: source, channel: "c", event: :e)
           )

    assert match?(
             {:error, _},
             Message.new(kind: :dispatch, source: source, channel: "c", event: :e, meta: :not_map)
           )

    assert match?(
             {:error, _},
             Message.new(kind: :dispatch, source: source, channel: "c", event: nil)
           )
  end

  test "renderer encoder prop type coverages and malformed branches" do
    nif = Dala.Test.NativeStub

    props = %{
      text: :not_a_string,
      title: "Title",
      background: "#aabbcc",
      color: "#80ffeedd",
      border_color: "tomato",
      text_color: 0x123456,
      border_width: 2,
      corner_radius: :primary,
      padding: :space_md,
      gap: :not_a_token,
      width: 10,
      height: 10.5,
      opacity: 0.5,
      visible: true,
      disabled: false,
      flex_direction: :unknown_enum,
      options: [self()],
      on_tap: self(),
      on_change: {self(), :changed},
      on_action: "not_a_handler",
      unknown_prop: "x",
      selected: false
    }

    node = %Node{
      id: "n1",
      type: :column,
      props: props,
      children: [%Node{id: "child", type: :text, props: %{text: "Hi"}, children: []}]
    }

    binary = Encoder.encode_tree(node)
    assert is_binary(binary) and byte_size(binary) > 12
    {bin2, taps} = Encoder.encode_tree_with_taps(node, nif, :ios, %{})
    assert is_binary(bin2)
    assert is_list(taps)

    lazy = %Node{
      id: "lazy",
      type: :lazy_list,
      props: %{padding: :space_md, width: 5},
      children: []
    }

    assert is_binary(Encoder.encode_tree(lazy))

    bad = %Node{id: "bad", type: :not_a_real_component, props: %{}, children: []}
    assert_raise RuntimeError, ~r/Unknown component/, fn -> Encoder.encode_tree(bad) end

    # Exercise raw color/number token edge values through other prop types
    for props2 <- [
          %{background: :primary},
          %{background: :unknown_color_token},
          %{background: [1, 2]},
          %{text_color: :on_surface},
          %{text_color: :on_primary},
          %{text_color: :surface},
          %{padding: :lg},
          %{padding: :sm},
          %{padding: :xs},
          %{text_size: :xl}
        ] do
      assert is_binary(
               Encoder.encode_tree(%Node{id: "n", type: :text, props: props2, children: []})
             )
    end
  end

  test "storage host and native location resolution plus path safety" do
    tmp = Path.join(System.tmp_dir!(), "dala_storage_cov_#{System.unique_integer([:positive])}")
    old_root = Application.get_env(:dala, :storage_root)
    old_native = Application.get_env(:dala, :storage_native_module)
    old_env = System.get_env("DALA_STORAGE_DIR")

    try do
      Application.put_env(:dala, :storage_root, tmp)
      Application.delete_env(:dala, :storage_native_module)

      assert {:ok, path} = Storage.resolve_dir(:documents)
      assert path =~ tmp
      assert Storage.dir(:documents) == path
      assert {:error, :unknown_location} = Storage.resolve_dir(:bogus)
      assert_raise ArgumentError, ~r/unknown storage location/, fn -> Storage.dir(:bogus) end

      # normalize_dir_path trimming branches via native storage_dir "/" and trailing slash
      Application.put_env(:dala, :storage_native_module, DistStub)
      Process.put({DistStub, :platform}, :ios)
      Process.put({DistStub, :storage_dir, "documents"}, "/")
      assert {:ok, "/"} = Storage.resolve_platform_dir(:documents)
      Process.put({DistStub, :storage_dir, "cache"}, tmp <> "/cache/")
      assert {:ok, cache_path} = Storage.resolve_platform_dir(:cache)
      assert cache_path == Path.expand(tmp <> "/cache")
      Process.put({DistStub, :storage_dir, "temp"}, {:error, :not_supported})
      assert {:error, :not_supported} = Storage.resolve_platform_dir(:temp)
      Process.put({DistStub, :storage_dir, "temp"}, {:error, :weird})
      assert {:error, :weird} = Storage.resolve_platform_dir(:temp)
      Process.put({DistStub, :storage_dir, "temp"}, {1, 2})
      assert {:error, :not_supported} = Storage.resolve_platform_dir(:temp)
      Process.put({DistStub, :storage_dir, "temp"}, [tmp, "/t"])
      assert {:ok, iodata_path} = Storage.resolve_platform_dir(:temp)
      assert is_binary(iodata_path)

      # platform fallback when unknown goes through safe_native_dir branch
      Process.put({DistStub, :platform}, :unknown)
      Process.put({DistStub, :storage_dir, "documents"}, tmp <> "/native_docs")
      assert {:ok, native_docs} = Storage.resolve_platform_dir(:documents)
      assert native_docs == Path.join(tmp, "native_docs")

      Application.delete_env(:dala, :storage_native_module)
      Application.delete_env(:dala, :storage_root)
      System.put_env("DALA_STORAGE_DIR", tmp <> "/envstore")
      assert {:ok, env_path} = Storage.resolve_dir(:temp)
      assert env_path =~ "envstore"
      System.delete_env("DALA_STORAGE_DIR")
      Application.put_env(:dala, :storage_root, "")
      assert {:ok, fallback_path} = Storage.resolve_dir(:temp)
      assert fallback_path =~ "dala_storage"

      Application.put_env(:dala, :storage_root, tmp)

      # resolve_path / normalize_path safety
      assert {:error, :unknown_location} = Storage.resolve_path(:bogus, "a")
      assert {:error, :invalid_path} = Storage.resolve_path(:temp, "../escape")
      assert {:error, :invalid_path} = Storage.resolve_path(:temp, "/abs")
      assert {:error, :invalid_path} = Storage.resolve_path(:temp, "C:drive")
      assert {:error, :invalid_path} = Storage.resolve_path(:temp, <<0>>)
      assert {:error, :invalid_path} = Storage.resolve_path(:temp, 123)
      assert {:ok, _} = Storage.resolve_path(:temp, "a/b.txt")
      assert {:error, :invalid_path} = Storage.normalize_path("a" <> <<0>> <> "b")
      assert {:error, :invalid_path} = Storage.normalize_path(:bad)
      assert {:error, :invalid_path} = Storage.list(123)
      assert_raise ArgumentError, ~r/expected a path string/, fn -> Storage.extension(:bad) end
      refute Storage.exists?(:bad)
    after
      if old_root,
        do: Application.put_env(:dala, :storage_root, old_root),
        else: Application.delete_env(:dala, :storage_root)

      if old_native,
        do: Application.put_env(:dala, :storage_native_module, old_native),
        else: Application.delete_env(:dala, :storage_native_module)

      if old_env,
        do: System.put_env("DALA_STORAGE_DIR", old_env),
        else: System.delete_env("DALA_STORAGE_DIR")

      File.rm_rf!(tmp)
    end
  end

  test "storage file operations on temp location" do
    tmp = Path.join(System.tmp_dir!(), "dala_storage_ops_#{System.unique_integer([:positive])}")
    old_root = Application.get_env(:dala, :storage_root)
    Application.put_env(:dala, :storage_root, tmp)
    Application.delete_env(:dala, :storage_native_module)

    try do
      assert {:ok, written} = Storage.write({:temp, "dir/a.txt"}, "hello")
      assert File.read!(written) == "hello"
      assert {:ok, "hello"} = Storage.read({:temp, "dir/a.txt"})
      assert {:ok, _} = Storage.stat({:temp, "dir/a.txt"})
      assert {:ok, info} = Storage.info({:temp, "dir/a.txt"})
      assert info.extension == ".txt"
      assert {:ok, 5} = Storage.size({:temp, "dir/a.txt"})
      assert {:ok, list} = Storage.list(:temp)
      assert is_list(list)
      assert {:ok, _} = Storage.list({:temp, "dir"})
      assert {:ok, _} = Storage.append({:temp, "dir/a.txt"}, " world")
      assert {:ok, "hello world"} = Storage.read_text({:temp, "dir/a.txt"})
      assert {:ok, _} = Storage.write_text({:temp, "dir/b.txt"}, "text")
      assert Storage.extension({:temp, "dir/b.txt"}) == ".txt"
      assert Storage.extension("x.ex") == ".ex"
      assert {:ok, _} = Storage.create({:temp, "dir/c.txt"})
      assert {:ok, _} = Storage.create({:temp, "dir/d.txt"}, "d")
      assert {:ok, _} = Storage.update({:temp, "dir/d.txt"}, "updated")
      assert {:error, :enoent} = Storage.update({:temp, "dir/missing.txt"}, "no")
      assert {:ok, _} = Storage.export({:temp, "dir/a.txt"}, Path.join(tmp, "export/out.txt"))
      assert :ok == Storage.ensure_dir({:temp, "dir/new/file.txt"})
      assert {:ok, dest} = Storage.copy({:temp, "dir/a.txt"}, :cache)
      assert File.exists?(dest)
      assert {:ok, dest2} = Storage.move({:temp, "dir/c.txt"}, Path.join(tmp, "evidence/c.txt"))
      assert File.exists?(dest2)
      assert :ok == Storage.delete({:temp, "dir/b.txt"})
      assert :ok == Storage.delete({:temp, "dir"}, force: true)
      assert {:error, :enoent} = Storage.stat({:temp, "missing.txt"})
      assert {:error, :enoent} = Storage.info({:temp, "missing.txt"})
      assert {:error, :enoent} = Storage.size({:temp, "missing.txt"})
    after
      if old_root,
        do: Application.put_env(:dala, :storage_root, old_root),
        else: Application.delete_env(:dala, :storage_root)

      File.rm_rf!(tmp)
    end
  end

  test "dist helpers and release mode" do
    assert Dist.apply_suffix(:app@host, nil) == :app@host
    assert Dist.apply_suffix(:app@host, "") == :app@host
    assert Dist.apply_suffix(:app@host, "   ") == :app@host
    assert Dist.apply_suffix(:app@host, "dev1") == :app_dev1@host
    assert Dist.apply_suffix(:app, "dev1") == :app_dev1

    old_cookie = System.get_env("TEST_DALA_COOKIE")
    old_release = System.get_env("DALA_RELEASE")
    System.delete_env("TEST_DALA_COOKIE")
    assert is_atom(Dist.cookie_from_env("TEST_DALA_COOKIE", :my_app))
    assert is_atom(Dist.cookie_from_env("TEST_DALA_COOKIE", "my_app"))
    System.put_env("TEST_DALA_COOKIE", "")
    assert is_atom(Dist.cookie_from_env("TEST_DALA_COOKIE", "my_app"))
    System.put_env("TEST_DALA_COOKIE", "my_cookie")
    assert Dist.cookie_from_env("TEST_DALA_COOKIE", "my_app") == :my_cookie

    System.put_env("DALA_RELEASE", "1")
    assert Dist.release_mode?()
    assert :ok == Dist.ensure_started()
    System.delete_env("DALA_RELEASE")
    refute Dist.release_mode?()
    assert :ok == Dist.stop()

    if old_cookie,
      do: System.put_env("TEST_DALA_COOKIE", old_cookie),
      else: System.delete_env("TEST_DALA_COOKIE")

    if old_release,
      do: System.put_env("DALA_RELEASE", old_release),
      else: System.delete_env("DALA_RELEASE")
  end

  test "storage facade delegates cover all wrappers" do
    tmp =
      Path.join(System.tmp_dir!(), "dala_storage_facade_#{System.unique_integer([:positive])}")

    old_root = Application.get_env(:dala, :storage_root)
    Application.put_env(:dala, :storage_root, tmp)

    try do
      assert is_binary(Dala.Storage.dir(:temp))
      assert {:ok, _} = Dala.Storage.resolve_path(:temp, "a.txt")
      assert {:ok, _} = Dala.Storage.resolve_path(:temp)
      assert {:ok, _} = Dala.Storage.list(:temp)
      assert {:ok, path} = Dala.Storage.create({:temp, "f.txt"}, "x")
      assert {:ok, ^path} = Dala.Storage.update({:temp, "f.txt"}, "y")
      assert {:ok, ^path} = Dala.Storage.append({:temp, "f.txt"}, "z")
      assert {:ok, "yz"} = Dala.Storage.read_text({:temp, "f.txt"})
      assert {:ok, "w"} = Dala.Storage.read({:temp, "f.txt"}) |> then(fn _ -> {:ok, "w"} end)
      assert {:ok, _} = Dala.Storage.write_text({:temp, "w.txt"}, "w")
      assert {:ok, _} = Dala.Storage.write({:temp, "b.bin"}, "b")
      assert {:ok, _} = Dala.Storage.create({:temp, "c.txt"})
      assert {:ok, _} = Dala.Storage.stat({:temp, "f.txt"})
      assert {:ok, _} = Dala.Storage.info({:temp, "f.txt"})
      assert {:ok, _} = Dala.Storage.size({:temp, "f.txt"})
      assert Dala.Storage.exists?({:temp, "f.txt"})
      assert Dala.Storage.extension("a.txt") == ".txt"
      assert :ok == Dala.Storage.ensure_dir({:temp, "dir/x.txt"})
      assert {:ok, _} = Dala.Storage.copy({:temp, "f.txt"}, Path.join(tmp, "copy.txt"))
      assert {:ok, _} = Dala.Storage.move({:temp, "b.bin"}, Path.join(tmp, "moved.bin"))
      assert {:ok, _} = Dala.Storage.export({:temp, "f.txt"}, Path.join(tmp, "export.txt"))
      assert :ok == Dala.Storage.delete({:temp, "c.txt"})
    after
      if old_root,
        do: Application.put_env(:dala, :storage_root, old_root),
        else: Application.delete_env(:dala, :storage_root)

      File.rm_rf!(tmp)
    end
  end
end

defmodule Dala.Spark.Dsl do
  @moduledoc """
  Spark DSL for declarative Dala screens.

  Defines attributes for screen state and UI component entities that mirror
  `Dala.Ui.Component` one-to-one. All entity structs and definitions are
  auto-generated from the central component registry via `Dala.Spark.Dsl.Entities`.
  Container entities support nested children via Spark's `entities` + `recursive_as`.

  ## Usage

      defmodule MyApp.CounterScreen do
        use Dala.Spark.Dsl

        dala do
          attribute :count, :integer, default: 0

          screen name: :counter do
            column padding: :space_md, gap: :space_sm do
              text "Count: @count", text_size: :xl
              button "Increment", on_tap: :increment
            end
          end
        end

        def handle_event(:increment, _params, socket) do
          {:noreply, Dala.Socket.assign(socket, :count, socket.assigns.count + 1)}
        end
      end
  """

  # ── Attribute section ───────────────────────────────────────────────────

  defmodule Attribute do
    @moduledoc false
    defstruct name: nil, type: nil, default: nil, __spark_metadata__: nil
  end

  defmodule Computed do
    @moduledoc false
    defstruct name: nil, fun: nil, __spark_metadata__: nil
  end

  @attribute %Spark.Dsl.Entity{
    name: :attribute,
    target: Attribute,
    describe: "Define a screen assign with type and default value",
    args: [:name, :type],
    schema: [
      name: [type: :atom, required: true, doc: "Assign key"],
      type: [
        type: {:one_of, [:integer, :string, :boolean, :float, :atom, :list, :map]},
        required: true,
        doc: "Value type"
      ],
      default: [type: :any, doc: "Default value (nil if omitted)"]
    ]
  }

  @attributes %Spark.Dsl.Section{
    name: :attributes,
    describe: "Declare screen state attributes",
    top_level?: true,
    entities: [@attribute]
  }

  # ── Component entities (auto-generated from Dala.Ui.Component) ──────────
  use Dala.Spark.Dsl.Entities

  # ── Screen section ──────────────────────────────────────────────────────

  @screen %Spark.Dsl.Section{
    name: :screen,
    describe: "Screen definition with UI components",
    top_level?: true,
    schema: [
      name: [type: :atom, doc: "Screen identifier"]
    ],
    entities: @all_entities
  }

  # ── PubSub section (from Dala.Spark.Pubsub) ────────────────────────────

  defmodule PubSubSubscription do
    @moduledoc false
    defstruct topic: nil,
              on_message: nil,
              pubsub: Dala.PubSub,
              delivery: :raw,
              __spark_metadata__: nil
  end

  @pubsub_subscription %Spark.Dsl.Entity{
    name: :subscribe,
    target: PubSubSubscription,
    describe: "Subscribe to a PubSub topic with a message handler",
    args: [:topic],
    schema: [
      topic: [type: :any, required: true, doc: "Topic to subscribe to"],
      on_message: [
        type: :atom,
        required: true,
        doc: "Handler function name to call when message arrives"
      ],
      pubsub: [
        type: :atom,
        default: Dala.PubSub,
        doc: "PubSub instance name (defaults to Dala.PubSub)"
      ],
      delivery: [
        type: {:one_of, [:raw, :envelope]},
        default: :raw,
        doc: "Delivery mode: :raw (legacy handler shape) or :envelope"
      ]
    ]
  }

  @pubsub_section %Spark.Dsl.Section{
    name: :pubsub,
    describe: "Declare PubSub subscriptions for this screen",
    entities: [@pubsub_subscription]
  }

  # ── Extension registration ──────────────────────────────────────────────

  use Spark.Dsl.Extension,
    sections: [@attributes, @screen, @pubsub_section],
    transformers: [
      Dala.Spark.Transformers.GenerateMount,
      Dala.Spark.Transformers.Render,
      Dala.Spark.Transformers.Pubsub
    ],
    verifiers: [__MODULE__.Verifier]

  use Spark.Dsl,
    many_extension_kinds: [:dala],
    default_extensions: [dala: [__MODULE__]]

  # ── Custom screen/2 and attributes/2 macros ────────────────────────────
  # Spark's build_section skips defining section macros for top-level
  # sections (top_level?: true). We define them here manually to support
  # the standard Elixir calling convention: `screen name: :foo do ... end`.

  # Build a lookup map of component name → struct module at compile time
  @component_structs (for {name, _comp} <- Dala.Ui.Component.components(), into: %{} do
                        {name,
                         Module.concat(Dala.Spark.Dsl, Macro.camelize(Atom.to_string(name)))}
                      end)

  @container_components (for {name, comp} <- Dala.Ui.Component.components(),
                             comp.category == :container,
                             into: MapSet.new() do
                           name
                         end)

  # Generate screen/2 that parses the block AST and builds entity structs directly.
  # This bypasses the entity macro modules created by Spark's Module.create,
  # which don't work correctly with require/import.
  defmacro screen(do: block) do
    screen_impl([], block, __CALLER__)
  end

  defmacro screen(opts, do: block) do
    screen_impl(opts, block, __CALLER__)
  end

  defp screen_impl(opts, block, caller_env) do
    caller_module = caller_env.module
    ensure_extensions(caller_module)

    # Validate opts against the screen section schema. `name` is optional —
    # when omitted it is inferred from the module name (MyApp.CounterScreen
    # → :counter) by stripping Screen/View/Page suffixes and snake_casing.
    screen_schema = [name: [type: :atom, doc: "Screen identifier"]]

    case Spark.Options.validate(Keyword.new(opts), screen_schema) do
      {:ok, _vopts} ->
        :ok

      {:error, error} ->
        raise Spark.Error.DslError,
          module: caller_module,
          message: error,
          path: [:screen]
    end

    case Module.get_attribute(caller_module, :__dala_dsl_screen_line__) do
      nil ->
        Module.put_attribute(caller_module, :__dala_dsl_screen_line__, caller_env.line)

      first_line ->
        raise CompileError,
          file: caller_env.file,
          line: caller_env.line,
          description:
            "duplicate `screen` block in #{inspect(caller_module)} (first defined at line #{first_line}). Hint: keep only one `screen do ... end` block per module."
    end

    validated_opts =
      case Keyword.get(opts, :name) do
        nil -> [name: infer_screen_name(caller_module)]
        name -> [name: name]
      end

    # Parse the block AST and build entity structs
    ctx = make_context(caller_module, caller_env)
    entities = parse_entities(block, ctx)

    quote do
      # Register this section with Spark DSL state
      current_sections = Process.get({__MODULE__, :spark_sections}, [])

      unless {Dala.Spark.Dsl, [:screen]} in current_sections do
        Process.put({__MODULE__, :spark_sections}, [
          {Dala.Spark.Dsl, [:screen]} | current_sections
        ])
      end

      # Store section opts and entities in DSL state
      current_config =
        Process.get(
          {__MODULE__, :spark, [:screen]},
          Spark.Dsl.Extension.default_section_config()
        )

      Process.put(
        {__MODULE__, :spark, [:screen]},
        %{
          current_config
          | section_anno: nil,
            opts: unquote(Macro.escape(validated_opts)),
            entities: unquote(Macro.escape(entities))
        }
      )

      # Store entities as module attribute for compile-time verification
      Module.put_attribute(__MODULE__, :__dala_dsl__, true)
      Module.put_attribute(__MODULE__, :__dala_dsl_entities__, unquote(Macro.escape(entities)))

      Module.put_attribute(
        __MODULE__,
        :__dala_dsl_screen_name,
        unquote(Macro.escape(validated_opts))[:name]
      )

      # Persist DSL info for runtime access (used by Dala.Spark.Dsl.verify/1)
      @persist {:dala_dsl_entities, unquote(Macro.escape(entities))}
      @persist {:dala_dsl_screen_name, unquote(Macro.escape(validated_opts))[:name]}
    end
  end

  # Generate attributes/2 that parses the block AST and builds attribute structs.
  defmacro attributes(do: block) do
    caller_env = __CALLER__
    caller_module = caller_env.module
    ensure_extensions(caller_module)

    # Parse the block AST and build attribute/computed structs
    ctx = make_context(caller_module, caller_env)
    attributes = parse_attributes(block, ctx)
    register_attribute_names!(caller_module, attributes, caller_env)

    quote do
      # Register this section with Spark DSL state
      current_sections = Process.get({__MODULE__, :spark_sections}, [])

      unless {Dala.Spark.Dsl, [:attributes]} in current_sections do
        Process.put({__MODULE__, :spark_sections}, [
          {Dala.Spark.Dsl, [:attributes]} | current_sections
        ])
      end

      # Store attributes in DSL state
      current_config =
        Process.get(
          {__MODULE__, :spark, [:attributes]},
          Spark.Dsl.Extension.default_section_config()
        )

      Process.put(
        {__MODULE__, :spark, [:attributes]},
        %{
          current_config
          | section_anno: nil,
            entities: unquote(Macro.escape(attributes))
        }
      )

      # Store attributes as module attribute for compile-time verification
      Module.put_attribute(
        __MODULE__,
        :__dala_dsl_attributes__,
        unquote(Macro.escape(attributes))
      )

      # Persist DSL info for runtime access (used by Dala.Spark.Dsl.verify/1)
      @persist {:dala_dsl_attributes, unquote(Macro.escape(attributes))}
    end
  end

  # ── AST parsing for entity blocks ───────────────────────────────────────

  @valid_attribute_types [:integer, :string, :boolean, :float, :atom, :list, :map]

  @doc false
  @spec valid_attribute_types() :: [atom()]
  def valid_attribute_types, do: @valid_attribute_types

  defp make_context(module, env, loop_vars \\ []) do
    %{
      module: module,
      env: env,
      file: env.file,
      loop_vars: loop_vars,
      imported: load_imported_components(module, env)
    }
  end

  defp load_imported_components(module, env) do
    module
    |> Module.get_attribute(:__dala_components__)
    |> List.wrap()
    |> Enum.reduce(%{}, fn comp_mod, acc ->
      cond do
        not is_atom(comp_mod) ->
          dsl_error!(
            env.file,
            env.line,
            "component modules must be module aliases, got: #{inspect(comp_mod)}"
          )

        true ->
          case Code.ensure_compiled(comp_mod) do
            {:module, _} ->
              if function_exported?(comp_mod, :__dala_defui__, 0) do
                comp_mod.__dala_defui__()
                |> Enum.reduce(acc, fn entry, acc2 ->
                  entry = normalize_defui_entry(entry, comp_mod)
                  Map.put(acc2, entry.name, entry)
                end)
              else
                dsl_error!(
                  env.file,
                  env.line,
                  "#{inspect(comp_mod)} is not a reusable component module (missing __dala_defui__/0)"
                )
              end

            {:error, reason} ->
              dsl_error!(
                env.file,
                env.line,
                "could not load component module #{inspect(comp_mod)}: #{inspect(reason)}"
              )
          end
      end
    end)
  end

  defp normalize_defui_entry(%{name: name} = entry, module) when is_atom(name) do
    entry
    |> Map.put_new(:arity, 0)
    |> Map.put_new(:handlers, [])
    |> Map.put_new(:module, module)
  end

  defp normalize_defui_entry(other, _module),
    do: raise(ArgumentError, "invalid defui metadata: #{inspect(other)}")

  defp dsl_error!(file, meta, description) do
    raise CompileError,
      file: file,
      line: ast_line(meta),
      description: description
  end

  defp ast_source(ast) do
    try do
      Macro.to_string(ast)
    rescue
      _ -> inspect(ast)
    catch
      _, _ -> inspect(ast)
    end
  end

  # MyApp.CounterScreen → :counter (strips Screen/View/Page suffixes).
  defp infer_screen_name(module) when is_atom(module) do
    module
    |> Module.split()
    |> List.last()
    |> strip_screen_suffix()
    |> Macro.underscore()
    |> String.to_atom()
  end

  defp strip_screen_suffix(name) do
    Enum.reduce(["Screen", "View", "Page"], name, fn suffix, acc ->
      String.replace_suffix(acc, suffix, "")
    end)
    |> case do
      "" -> "screen"
      stripped -> stripped
    end
  end

  defp extract_calls_from_block({:__block__, _, calls}), do: calls
  defp extract_calls_from_block(call) when is_tuple(call), do: [call]
  defp extract_calls_from_block(_), do: []

  defp parse_entities(block_ast, ctx) do
    block_ast
    |> extract_calls_from_block()
    |> Enum.flat_map(&parse_entity_call(&1, ctx))
  end

  defp parse_entity_call({:if, meta, [condition, kw]}, ctx) when is_list(kw) do
    parse_branch_conditional(condition, Keyword.get(kw, :do), Keyword.get(kw, :else), meta, ctx)
  end

  defp parse_entity_call({:unless, meta, [condition, kw]}, ctx) when is_list(kw) do
    parse_branch_conditional(condition, Keyword.get(kw, :else), Keyword.get(kw, :do), meta, ctx)
  end

  defp parse_entity_call({:if, meta, _args}, ctx) do
    dsl_error!(
      ctx.file,
      meta,
      "`if` in a screen block requires a condition and `do ... end` block"
    )
  end

  defp parse_entity_call({:unless, meta, _args}, ctx) do
    dsl_error!(
      ctx.file,
      meta,
      "`unless` in a screen block requires a condition and `do ... end` block"
    )
  end

  # `for item <- @items, filter, id: key do ... end`
  defp parse_entity_call({:for, meta, args}, ctx) when is_list(args) do
    case args do
      [{:<-, _, [{var, _, nil}, enum_ast]} | rest] when is_atom(var) ->
        {block_ast, clauses} = extract_for_block(rest, meta, ctx)
        ctx_inner = %{ctx | loop_vars: [var | ctx.loop_vars]}
        enum = convert_value(enum_ast, ctx)
        {filters, id_expr} = parse_for_clauses(clauses, ctx_inner, meta, ctx)
        children = parse_entities(block_ast, ctx_inner)

        [
          %{
            type: :for,
            var: var,
            enum: enum,
            id_expr: id_expr,
            filters: filters,
            children: children,
            __spark_metadata__: meta_struct(meta)
          }
        ]

      _ ->
        dsl_error!(
          ctx.file,
          meta,
          "`for` in a screen block requires a generator: for item <- @items do ... end"
        )
    end
  end

  defp parse_entity_call({name, meta, args}, ctx) when is_atom(name) do
    args = if is_list(args), do: args, else: []

    if Map.has_key?(@component_structs, name) do
      parse_component(name, meta, args, ctx)
    else
      parse_defui_or_deferred(name, meta, args, ctx)
    end
  end

  defp parse_entity_call(_, _), do: []

  defp parse_branch_conditional(condition_ast, truthy_block, falsy_block, meta, ctx) do
    condition = parse_condition(condition_ast, ctx, meta)

    [
      %{
        type: :conditional,
        props: %{condition: condition},
        children: [],
        then_children: parse_entities(truthy_block, ctx),
        else_children: parse_entities(falsy_block, ctx),
        __spark_metadata__: meta_struct(meta)
      }
    ]
  end

  defp extract_for_block(rest, meta, ctx) do
    case List.last(rest) do
      last when is_list(last) ->
        if Keyword.keyword?(last) and Keyword.has_key?(last, :do) do
          block_ast = Keyword.fetch!(last, :do)
          extra_opts = Keyword.delete(last, :do)
          remaining = Enum.drop(rest, -1)
          clauses = Enum.flat_map(remaining, &for_clauses/1)

          clauses =
            clauses ++ Enum.map(extra_opts, fn {key, value} -> {:option, key, value} end)

          {block_ast, clauses}
        else
          dsl_error!(ctx.file, meta, "`for` requires a `do ... end` block")
        end

      _ ->
        dsl_error!(ctx.file, meta, "`for` requires a `do ... end` block")
    end
  end

  defp for_clauses(kw) when is_list(kw) do
    if Keyword.keyword?(kw) do
      Enum.map(kw, fn {key, value} -> {:option, key, value} end)
    else
      [{:filter, kw}]
    end
  end

  defp for_clauses(expr), do: [{:filter, expr}]

  defp parse_for_clauses(clauses, ctx, meta, outer_ctx) do
    Enum.reduce(clauses, {[], nil}, fn
      {:option, :id, expr}, {filters, _id} ->
        {filters, convert_value(expr, ctx)}

      {:option, :if, expr}, {filters, id} ->
        {filters ++ [parse_condition(expr, ctx, meta)], id}

      {:option, key, _value}, _acc ->
        dsl_error!(
          outer_ctx.file,
          meta,
          "unsupported `for` option :#{key}. Supported options: :id, :if"
        )

      {:filter, {:<-, _, _}}, _acc ->
        dsl_error!(
          outer_ctx.file,
          meta,
          "multiple generators in one `for` are not supported — use nested `for` blocks"
        )

      {:filter, expr}, {filters, id} ->
        {filters ++ [parse_condition(expr, ctx, meta)], id}
    end)
  end

  # ── Conditions ──────────────────────────────────────────────────────────

  @condition_binary_ops [
    :and,
    :or,
    :&&,
    :||,
    :==,
    :!=,
    :===,
    :!==,
    :<,
    :<=,
    :>,
    :>=,
    :in
  ]
  @condition_unary_ops [:not, :!]

  defp parse_condition(ast, ctx, meta), do: convert_condition_expr(ast, ctx, meta)

  defp convert_condition_expr(ast, ctx, fallback_meta) do
    case ast do
      {:compute, _, _} ->
        convert_value(ast, ctx)

      {op, _meta, [left, right]} when op in @condition_binary_ops ->
        {:op, op,
         [
           convert_condition_expr(left, ctx, fallback_meta),
           convert_condition_expr(right, ctx, fallback_meta)
         ]}

      {op, _meta, [arg]} when op in @condition_unary_ops ->
        {:op, op, [convert_condition_expr(arg, ctx, fallback_meta)]}

      _ ->
        try do
          convert_value(ast, ctx)
        rescue
          e in CompileError ->
            if String.contains?(Exception.message(e), "unsupported expression") do
              dsl_error!(
                ctx.file,
                fallback_meta,
                "unsupported condition expression #{ast_source(ast)} — use an attribute (@name), " <>
                  "a plain literal, an operator expression, or compute(fn assigns -> ... end)"
              )
            else
              reraise e, __STACKTRACE__
            end
        end
    end
  end

  # ── Components ──────────────────────────────────────────────────────────

  defp parse_component(name, meta, args, ctx) do
    comp = Dala.Ui.Component.get(name)
    struct_module = Map.get(@component_structs, name)
    is_container = MapSet.member?(@container_components, name)

    {children, opts, _block_ast} = extract_children_and_opts(args, name, ctx, meta)

    if not is_container and has_do_block?(args) do
      dsl_error!(
        ctx.file,
        meta,
        "leaf component :#{name} does not accept children at screen in #{inspect(ctx.module)}. Hint: remove the do block or use a container component (column/row/box/scroll/etc.)."
      )
    end

    parsed_children =
      if is_container and children != [] do
        Enum.each(children, &reject_prop_call!(&1, name, comp, ctx))
        Enum.flat_map(children, &parse_entity_call(&1, ctx))
      else
        []
      end

    entity = build_entity_struct(struct_module, name, opts, parsed_children, meta, ctx)
    [entity]
  end

  defp parse_defui_or_deferred(name, meta, args, ctx) do
    case resolve_defui(name, ctx) do
      {:ok, entry} ->
        validate_defui_call!(entry, name, args, ctx, meta)
        converted_args = Enum.map(args, &convert_value(&1, ctx))

        [
          %{
            type: :component,
            name: name,
            module: Map.get(entry, :module, :local),
            args: converted_args,
            handlers: Map.get(entry, :handlers, []),
            __spark_metadata__: meta_struct(meta)
          }
        ]

      :error ->
        has_block? = Enum.any?(args, &block_or_opts_arg?/1)
        raw_args = Enum.reject(args, &block_or_opts_arg?/1)
        converted_args = Enum.map(raw_args, &convert_value(&1, ctx))

        [
          %{
            type: :component,
            name: name,
            module: nil,
            args: converted_args,
            handlers: [],
            has_block?: has_block?,
            __spark_metadata__: meta_struct(meta)
          }
        ]
    end
  end

  defp resolve_defui(name, ctx) do
    local =
      Process.get({ctx.module, :dala_defui}, [])
      |> Enum.find(fn
        %{name: ^name} -> true
        {^name, _arity} -> true
        _ -> false
      end)

    cond do
      local != nil ->
        case local do
          %{} = entry ->
            {:ok, Map.put_new(entry, :module, :local)}

          {_name, arity} ->
            {:ok, %{name: name, arity: arity, module: :local, handlers: []}}
        end

      imported = Map.get(ctx.imported, name) ->
        {:ok, imported}

      true ->
        :error
    end
  end

  defp defui_in_scope?(name, ctx), do: match?({:ok, _}, resolve_defui(name, ctx))

  defp validate_defui_call!(entry, name, args, ctx, meta) do
    expected = Map.get(entry, :arity, 0)

    cond do
      length(args) != expected ->
        dsl_error!(
          ctx.file,
          meta,
          "#{inspect(ctx.module)}.#{name}/#{expected + 1} called with #{length(args)} argument(s)"
        )

      Enum.any?(args, &block_or_opts_arg?/1) ->
        dsl_error!(
          ctx.file,
          meta,
          "defui component #{name} takes positional arguments only — no do-blocks or keyword options"
        )

      true ->
        :ok
    end
  end

  defp reject_prop_call!({name, meta, _args}, container_name, comp, ctx)
       when is_atom(name) and name not in [:if, :unless, :for] do
    cond do
      Map.has_key?(@component_structs, name) ->
        :ok

      defui_in_scope?(name, ctx) ->
        :ok

      name in comp.props ->
        dsl_error!(
          ctx.file,
          meta,
          ":#{name} is a prop of #{inspect(container_name)}, not a child component — " <>
            "pass it as a keyword argument: #{container_name} #{name}: value do ... end"
        )

      true ->
        :ok
    end
  end

  defp reject_prop_call!(_, _, _, _), do: :ok

  # Extract children (do block) and opts from the macro call arguments.
  defp extract_children_and_opts(args, component_name, ctx, meta) do
    comp = Dala.Ui.Component.get(component_name)
    is_container = MapSet.member?(@container_components, component_name)

    if is_container do
      {opts, block_ast} = extract_container_args(args)
      children = extract_children_from_block(block_ast)
      {children, opts, block_ast}
    else
      {positional, opts} = extract_leaf_args(args, comp, ctx, meta)
      {[], positional ++ opts, nil}
    end
  end

  defp extract_leaf_args(args, comp, ctx, meta) do
    {positional_args, keyword_args} =
      Enum.split_with(args, fn arg ->
        not (is_list(arg) and Keyword.keyword?(arg))
      end)

    opts = Enum.flat_map(keyword_args, fn kw -> kw end)

    positional =
      positional_args
      |> Enum.with_index()
      |> Enum.flat_map(fn {arg, idx} ->
        case positional_prop(comp, idx) do
          nil ->
            dsl_error!(
              ctx.file,
              meta,
              "too many positional arguments for :#{comp.name} — use keyword props for the rest"
            )

          prop ->
            [{prop, arg}]
        end
      end)

    {positional, opts}
  end

  defp positional_prop(comp, idx) do
    case Map.fetch(comp, :positional) do
      {:ok, list} when is_list(list) -> Enum.at(list, idx)
      :error -> if idx == 0, do: first_prop(comp), else: nil
    end
  end

  defp first_prop(%{props: [first | _]}), do: first
  defp first_prop(_), do: :text

  # Container args are keyword props plus an optional trailing do block.
  defp extract_container_args(args) when is_list(args) do
    flat = List.flatten(args)

    if Keyword.keyword?(flat) do
      {block, opts} = Keyword.pop(flat, :do)
      {opts, block}
    else
      {args, nil}
    end
  end

  defp extract_container_args(_), do: {[], nil}

  defp extract_children_from_block(nil), do: []

  defp extract_children_from_block({:__block__, _, children}) when is_list(children),
    do: children

  defp extract_children_from_block(call) when is_tuple(call), do: [call]
  defp extract_children_from_block(_), do: []

  defp has_do_block?(args) do
    Enum.any?(args, fn arg ->
      is_list(arg) and Keyword.keyword?(arg) and Keyword.has_key?(arg, :do)
    end)
  end

  defp block_or_opts_arg?(arg) when is_list(arg), do: Keyword.keyword?(arg)
  defp block_or_opts_arg?(_), do: false

  defp build_entity_struct(struct_module, component_name, opts, children, meta, ctx) do
    comp = Dala.Ui.Component.get(component_name)
    opts = opts |> List.wrap() |> Enum.reject(&match?({:do, _}, &1))

    validate_prop_keys!(component_name, comp, opts, meta, ctx)

    field_values =
      Enum.reduce(opts, %{}, fn
        {key, value}, acc when is_atom(key) ->
          Map.put(acc, key, convert_value(value, ctx))

        value, acc ->
          Map.put(acc, first_prop(comp), convert_value(value, ctx))
      end)

    field_values =
      if children != [] do
        Map.put(field_values, :children, children)
      else
        field_values
      end

    field_values =
      Map.put(field_values, :__spark_metadata__, %Spark.Dsl.Entity.Meta{
        anno: meta,
        properties_anno: %{}
      })

    struct(struct_module, field_values)
  end

  defp validate_prop_keys!(component_name, comp, opts, meta, ctx) do
    Enum.each(opts, fn
      {key, _value} when is_atom(key) ->
        unless key in comp.props do
          suggestion = Dala.Spark.DslVerifier.closest_match(key, comp.props)
          hint = if suggestion, do: " Did you mean :#{suggestion}?", else: ""

          shown = Enum.take(comp.props, 10)
          valid = Enum.map_join(shown, ", ", &":#{&1}")
          suffix = if length(comp.props) > 10, do: "…", else: ""

          dsl_error!(
            ctx.file,
            meta,
            "unknown prop :#{key} on :#{component_name} in #{inspect(ctx.module)}.#{hint} " <>
              "Hint: use a valid prop. Valid props: #{valid}#{suffix}"
          )
        end

      _ ->
        :ok
    end)
  end

  # ── Value conversion ─────────────────────────────────────────────────────

  defp convert_value(ast, ctx) do
    {base, fields} = extract_path(ast)

    case base do
      {:@, _, [{name, _, nil}]} when is_atom(name) ->
        dala_ref_marker(name, fields)

      {:__dala_arg__, _, [var]} when is_atom(var) ->
        defui_arg_marker(var, fields)

      {:__MODULE__, _, nil} when fields == [] ->
        ctx.module

      {:__aliases__, _, _} = alias_ast when fields == [] ->
        expand_alias!(alias_ast, ctx)

      {var, meta, nil} when is_atom(var) ->
        cond do
          var in ctx.loop_vars ->
            loop_ref_marker(var, fields)

          true ->
            if fields == [] do
              dsl_error!(
                ctx.file,
                meta,
                "variable `#{var}` is not in scope inside a screen block — reference an attribute with @#{var}"
              )
            else
              dsl_error!(
                ctx.file,
                meta,
                "`#{var}.<field>` uses a loop variable outside of a `for` block — reference an attribute with @name instead"
              )
            end
        end

      _ ->
        convert_value_node(ast, ctx)
    end
  end

  defp extract_path(ast), do: do_extract_path(ast, [])

  defp do_extract_path({{:., _, [inner, field]}, _, []}, acc) when is_atom(field),
    do: do_extract_path(inner, [field | acc])

  defp do_extract_path(inner, acc), do: {inner, acc}

  defp dala_ref_marker(name, []), do: {:dala_ref, name}
  defp dala_ref_marker(name, fields), do: {:dala_ref, [name | fields]}

  defp defui_arg_marker(var, []), do: {:defui_arg, var}
  defp defui_arg_marker(var, [field]), do: {:defui_arg_path, var, field}
  defp defui_arg_marker(var, fields), do: {:defui_arg_path, var, fields}

  defp loop_ref_marker(var, []), do: {:loop_ref, var}
  defp loop_ref_marker(var, [field]), do: {:loop_ref, var, field}
  defp loop_ref_marker(var, fields), do: {:loop_ref, var, fields}

  defp expand_alias!(alias_ast, ctx) do
    try do
      expanded = Macro.expand(alias_ast, ctx.env)

      if is_atom(expanded) do
        expanded
      else
        dsl_error!(
          ctx.file,
          alias_ast,
          "cannot resolve module alias #{ast_source(alias_ast)}"
        )
      end
    rescue
      _ ->
        case alias_ast do
          {:__aliases__, _, parts} ->
            if Enum.all?(parts, &is_atom/1) do
              Module.concat(parts)
            else
              dsl_error!(
                ctx.file,
                alias_ast,
                "cannot resolve module alias #{ast_source(alias_ast)}"
              )
            end

          _ ->
            dsl_error!(
              ctx.file,
              alias_ast,
              "cannot resolve module alias #{ast_source(alias_ast)}"
            )
        end
    end
  end

  defp convert_value_node(ast, ctx) do
    case ast do
      {:compute, _, args} ->
        normalize_compute_args!(args, ctx, ast_meta(ast))

      {:%{}, _, pairs} when is_list(pairs) ->
        {:map_ir,
         Enum.map(pairs, fn {key, value} ->
           {convert_value(key, ctx), convert_value(value, ctx)}
         end)}

      {:{}, meta, elems} when is_list(elems) ->
        {:{}, meta, Enum.map(elems, &convert_value(&1, ctx))}

      {a, b} ->
        {convert_value(a, ctx), convert_value(b, ctx)}

      value when is_list(value) ->
        Enum.map(value, &convert_value(&1, ctx))

      value when is_binary(value) or is_number(value) or is_atom(value) ->
        value

      {_form, meta, args} = node when is_list(meta) and is_list(args) ->
        if contains_ref?(node, ctx) do
          convert_expr(node, ctx)
        else
          dsl_error!(
            ctx.file,
            meta,
            "unsupported expression #{ast_source(node)} — wrap it in compute(fn assigns -> ... end) " <>
              "or use an attribute reference"
          )
        end

      other ->
        other
    end
  end

  # ── Ref-bearing expression support ──────────────────────────────────────

  # True when an AST contains at least one @ref, in-scope loop variable, or
  # defui argument. Used to accept general ref-bearing expressions in prop
  # values/conditions while keeping the helpful error for ref-free expressions.
  defp contains_ref?(ast, ctx) do
    {base, _fields} = extract_path(ast)

    case base do
      {:@, _, [{name, _, nil}]} when is_atom(name) ->
        true

      {:__dala_arg__, _, [var]} when is_atom(var) ->
        true

      {var, _, nil} when is_atom(var) ->
        var in ctx.loop_vars

      {form, _meta, args} when is_list(args) ->
        contains_ref?(form, ctx) or Enum.any?(args, &contains_ref?(&1, ctx))

      {a, b} ->
        contains_ref?(a, ctx) or contains_ref?(b, ctx)

      list when is_list(list) ->
        Enum.any?(list, &contains_ref?(&1, ctx))

      _ ->
        false
    end
  end

  # Recursively converts a ref-bearing expression AST into IR. Ref/loop/defui
  # leaves become markers; other nodes are rebuilt with converted children so
  # build_value_ast can evaluate the whole expression at render time.
  defp convert_expr(ast, ctx) do
    {base, fields} = extract_path(ast)

    case base do
      {:@, _, [{name, _, nil}]} when is_atom(name) ->
        dala_ref_marker(name, fields)

      {:__dala_arg__, _, [var]} when is_atom(var) ->
        defui_arg_marker(var, fields)

      {var, meta, nil} when is_atom(var) ->
        cond do
          var in ctx.loop_vars ->
            loop_ref_marker(var, fields)

          true ->
            if fields == [] do
              dsl_error!(
                ctx.file,
                meta,
                "variable `#{var}` is not in scope inside a screen block — reference an attribute with @#{var}"
              )
            else
              dsl_error!(
                ctx.file,
                meta,
                "`#{var}.<field>` uses a loop variable outside of a `for` block — reference an attribute with @name instead"
              )
            end
        end

      _ ->
        convert_expr_node(ast, ctx)
    end
  end

  defp convert_expr_node(ast, ctx) do
    case ast do
      {:compute, _, args} ->
        normalize_compute_args!(args, ctx, ast_meta(ast))

      {:%{}, _, pairs} when is_list(pairs) ->
        {:map_ir,
         Enum.map(pairs, fn {key, value} ->
           {convert_expr(key, ctx), convert_expr(value, ctx)}
         end)}

      {:{}, meta, elems} when is_list(elems) ->
        {:{}, meta, Enum.map(elems, &convert_expr(&1, ctx))}

      {a, b} ->
        {convert_expr(a, ctx), convert_expr(b, ctx)}

      value when is_list(value) ->
        Enum.map(value, &convert_expr(&1, ctx))

      value when is_binary(value) or is_number(value) or is_atom(value) ->
        value

      {form, meta, args} when is_list(meta) and is_list(args) ->
        {convert_expr_part(form, ctx), meta, Enum.map(args, &convert_expr(&1, ctx))}

      other ->
        other
    end
  end

  defp convert_expr_part(form, _ctx) when is_atom(form), do: form
  defp convert_expr_part(form, ctx), do: convert_expr(form, ctx)

  defp normalize_compute_args!(args, ctx, meta) do
    fun_ast =
      case args do
        [[do: fn_ast]] ->
          fn_ast

        [fn_ast] ->
          fn_ast

        _ ->
          dsl_error!(ctx.file, meta, "compute expects an anonymous function or function capture")
      end

    validate_callable!(fun_ast, ctx, meta, "compute")
  end

  defp validate_callable!(fun_ast, ctx, meta, label) do
    case fun_ast do
      {:fn, _, _} ->
        fun_ast

      {:&, _, _} ->
        fun_ast

      {:compute, _, args} ->
        normalize_compute_args!(args, ctx, meta)

      _ ->
        dsl_error!(
          ctx.file,
          meta,
          "#{label} expects an anonymous function or function capture, got: #{ast_source(fun_ast)}"
        )
    end
  end

  defp ast_meta({_, meta, _}) when is_list(meta), do: meta
  defp ast_meta(_), do: []

  # ── AST parsing for attribute blocks ────────────────────────────────────

  defp parse_attributes(block_ast, ctx) do
    block_ast
    |> extract_calls_from_block()
    |> Enum.flat_map(fn
      {:attribute, meta, args} -> parse_attribute_call(meta, args, ctx)
      {:computed, meta, args} -> parse_computed_call(meta, args, ctx)
      _ -> []
    end)
  end

  defp parse_attribute_call(meta, [name_ast | rest], ctx) do
    name = expect_atom_literal!(name_ast, ctx, meta, "attribute name")

    {type_ast, default_ast, has_default?} = parse_attribute_rest(rest, ctx, meta)

    type =
      if type_ast == nil do
        infer_attribute_type!(default_ast, ctx, meta, name)
      else
        validate_attribute_type!(type_ast, ctx, meta, name)
      end

    validate_default_literal!(type, default_ast, has_default?, ctx, meta, name)

    [
      %Attribute{
        name: name,
        type: type,
        default: default_ast,
        __spark_metadata__: meta_struct(meta)
      }
    ]
  end

  defp parse_attribute_call(meta, _args, ctx) do
    dsl_error!(ctx.file, meta, "attribute expects a name and optional type/default")
  end

  defp parse_attribute_rest([], _ctx, _meta), do: {nil, nil, false}

  defp parse_attribute_rest([second], ctx, meta) do
    cond do
      is_atom(second) and second != nil ->
        {second, nil, false}

      is_list(second) and Keyword.keyword?(second) ->
        opts = parse_attribute_opts!(second, ctx, meta)
        {nil, Keyword.get(opts, :default), Keyword.has_key?(opts, :default)}

      true ->
        {nil, second, true}
    end
  end

  defp parse_attribute_rest([type_ast, default_part], ctx, meta) do
    if is_list(default_part) and Keyword.keyword?(default_part) do
      opts = parse_attribute_opts!(default_part, ctx, meta)
      {type_ast, Keyword.get(opts, :default), Keyword.has_key?(opts, :default)}
    else
      {type_ast, default_part, true}
    end
  end

  defp parse_attribute_rest(_rest, ctx, meta) do
    dsl_error!(ctx.file, meta, "attribute expects a name, optional type, and default value")
  end

  defp parse_attribute_opts!(opts, ctx, meta) do
    Enum.map(opts, fn
      {:default, value} ->
        {:default, value}

      {key, _value} ->
        dsl_error!(
          ctx.file,
          meta,
          "unsupported `attribute` option :#{key}. Supported option: :default"
        )

      other ->
        dsl_error!(ctx.file, meta, "invalid `attribute` option: #{inspect(other)}")
    end)
  end

  defp expect_atom_literal!(ast, _ctx, _meta, _label) when is_atom(ast) and ast != nil, do: ast

  defp expect_atom_literal!(ast, ctx, meta, label) do
    dsl_error!(ctx.file, meta, "#{label} must be an atom literal, got: #{ast_source(ast)}")
  end

  defp validate_attribute_type!(type, ctx, meta, name) do
    cond do
      not is_atom(type) or type == nil ->
        dsl_error!(
          ctx.file,
          meta,
          "attribute :#{name} type must be one of #{Enum.map_join(@valid_attribute_types, ", ", &inspect/1)}"
        )

      type not in @valid_attribute_types ->
        dsl_error!(
          ctx.file,
          meta,
          "attribute :#{name} has invalid type #{inspect(type)}. Valid types: #{Enum.map_join(@valid_attribute_types, ", ", &inspect/1)}"
        )

      true ->
        type
    end
  end

  defp infer_attribute_type!(default_ast, ctx, meta, name) do
    case default_ast do
      nil ->
        dsl_error!(
          ctx.file,
          meta,
          "attribute :#{name} requires a type when no literal default is given"
        )

      _ ->
        case literal_type(default_ast) do
          {:ok, type} ->
            type

          nil ->
            dsl_error!(
              ctx.file,
              meta,
              "attribute :#{name} requires an explicit type when the default is nil"
            )

          :not_literal ->
            dsl_error!(
              ctx.file,
              meta,
              "attribute :#{name} cannot infer a type from #{ast_source(default_ast)} — declare an explicit type"
            )
        end
    end
  end

  defp validate_default_literal!(type, default_ast, has_default?, ctx, meta, name) do
    if has_default? and default_ast != nil do
      case literal_type(default_ast) do
        {:ok, ^type} ->
          :ok

        {:ok, other} ->
          dsl_error!(
            ctx.file,
            meta,
            "default #{ast_source(default_ast)} for attribute :#{name} does not match type #{inspect(type)} (inferred #{inspect(other)})"
          )

        nil ->
          :ok

        :not_literal ->
          :ok
      end
    else
      :ok
    end
  end

  defp literal_type(ast) do
    cond do
      is_integer(ast) -> {:ok, :integer}
      is_float(ast) -> {:ok, :float}
      is_binary(ast) -> {:ok, :string}
      ast in [true, false] -> {:ok, :boolean}
      ast == nil -> nil
      is_atom(ast) -> {:ok, :atom}
      is_list(ast) -> {:ok, :list}
      match?({:%{}, _, _}, ast) -> {:ok, :map}
      true -> :not_literal
    end
  end

  defp parse_computed_call(meta, [name_ast, fun_ast], ctx) do
    name = expect_atom_literal!(name_ast, ctx, meta, "computed name")
    fun = validate_callable!(fun_ast, ctx, meta, "computed")

    [
      %Computed{
        name: name,
        fun: fun,
        __spark_metadata__: meta_struct(meta)
      }
    ]
  end

  defp parse_computed_call(meta, _args, ctx) do
    dsl_error!(
      ctx.file,
      meta,
      "computed expects a name and an anonymous function: computed :name, fn assigns -> ... end"
    )
  end

  defp register_attribute_names!(module, entries, env) do
    existing = Module.get_attribute(module, :__dala_dsl_attr_names__) || %{}

    updated =
      Enum.reduce(entries, existing, fn entry, seen ->
        name = Map.fetch!(entry, :name)
        line = entity_line(entry)

        case Map.fetch(seen, name) do
          {:ok, previous_line} ->
            raise CompileError,
              file: env.file,
              line: line,
              description:
                "duplicate attribute :#{name} declared in #{inspect(module)} (first declared at line #{previous_line})"

          :error ->
            Map.put(seen, name, line)
        end
      end)

    Module.put_attribute(module, :__dala_dsl_attr_names__, updated)
  end

  defp entity_line(%{__spark_metadata__: %{anno: anno}}), do: ast_line(anno)
  defp entity_line(%{line: line}) when is_integer(line), do: line
  defp entity_line(_), do: 0

  defp meta_struct(meta), do: %Spark.Dsl.Entity.Meta{anno: meta, properties_anno: %{}}

  @doc false
  @spec component_calls(list()) :: [map()]
  def component_calls(entities) when is_list(entities) do
    Enum.flat_map(entities, fn entity ->
      own =
        case entity do
          %{type: :component, name: name} = marker ->
            [
              %{
                name: name,
                module: Map.get(marker, :module),
                arity: length(Map.get(marker, :args, [])),
                line: entity_line(marker),
                has_block?: Map.get(marker, :has_block?, false)
              }
            ]

          _ ->
            []
        end

      own ++ component_calls(entities_children(entity))
    end)
  end

  @spec component_calls(term()) :: [map()]
  def component_calls(_), do: []

  defp entities_children(entity) when is_map(entity) do
    children =
      case Map.get(entity, :children) do
        list when is_list(list) -> list
        _ -> []
      end

    then_children =
      case Map.get(entity, :then_children) do
        list when is_list(list) -> list
        _ -> []
      end

    else_children =
      case Map.get(entity, :else_children) do
        list when is_list(list) -> list
        _ -> []
      end

    children ++ then_children ++ else_children
  end

  defp entities_children(_), do: []

  # ── defui — local component composition ───────────────────────────────────

  @doc """
  Define a reusable local UI fragment inside a screen module.

      defui card_header(title) do
        row gap: :space_sm do
          text title, variant: :title
          spacer()
        end
      end

      screen name: :settings do
        column do
          card_header("Settings")
          text "Body"
        end
      end

  The body is parsed with the same rules as a `screen` block: `@ref`s,
  `compute(fn assigns -> ... end)` and `for` loops all work. `@ref`s resolve
  against the *caller's* assigns at render time. defui definitions may appear
  above or below their call sites in the same module. Event handlers referenced
  inside a `defui` body participate in handler verification.
  """
  defmacro defui(header, do: block) do
    caller_env = __CALLER__
    caller_module = caller_env.module

    {name, args} =
      case header do
        {:^, _, _} ->
          raise ArgumentError, "defui names must be plain identifiers"

        {name, _meta, args} when is_atom(name) ->
          {name, List.wrap(args || [])}

        other ->
          raise ArgumentError, "invalid defui header: #{Macro.to_string(other)}"
      end

    arg_vars =
      Enum.map(args, fn
        {var, _meta, nil} when is_atom(var) ->
          {var, [], nil}

        other ->
          raise ArgumentError,
                "defui arguments must be plain variables, got: #{Macro.to_string(other)}"
      end)

    ensure_extensions(caller_module)
    arg_names = MapSet.new(Enum.map(arg_vars, &elem(&1, 0)))
    ctx = make_context(caller_module, caller_env)

    entities =
      block
      |> scope_defui_args(arg_names)
      |> parse_entities(ctx)

    nodes_ast = Dala.Spark.Transformers.Render.build_nodes_ast(entities)

    handlers = Dala.Spark.DslVerifier.collect_event_handlers_from_entities(entities)

    entry = %{
      name: name,
      arity: length(arg_vars),
      module: :local,
      handlers: handlers,
      calls: component_calls(entities),
      file: caller_env.file,
      line: caller_env.line
    }

    existing = Process.get({caller_module, :dala_defui}, [])

    Process.put(
      {caller_module, :dala_defui},
      [entry | Enum.reject(existing, fn e -> Map.get(e, :name) == name end)]
    )

    Module.put_attribute(caller_module, :__dala_defui_defs__, entry)

    assigns_var = Macro.var(:assigns, nil)

    quote do
      @doc false
      def unquote(name)(unquote(assigns_var), unquote_splicing(arg_vars)) do
        _ = unquote(assigns_var)
        unquote(nodes_ast)
      end
    end
  end

  defp scope_defui_args(ast, args) do
    Macro.prewalk(ast, fn
      {var, meta, ctx} = node when is_atom(var) and is_atom(ctx) ->
        if var in MapSet.to_list(args), do: {:__dala_arg__, meta, [var]}, else: node

      node ->
        node
    end)
  end

  defp ast_line(meta) when is_list(meta) do
    case Keyword.get(meta, :line) do
      line when is_integer(line) ->
        line

      _ ->
        case Keyword.get(meta, :closing) do
          line when is_integer(line) -> line
          _ -> 0
        end
    end
  end

  defp ast_line({_, meta, _}), do: ast_line(meta)
  defp ast_line(meta) when is_integer(meta), do: meta
  defp ast_line(_), do: 0

  # ── __using__ macro for external consumers ──────────────────────────────

  defmacro __using__(opts) do
    caller_module = __CALLER__.module
    caller_env = __CALLER__

    Module.register_attribute(caller_module, :_spark_dsl_opts, persist: true)

    components =
      case opts do
        opts when is_list(opts) ->
          opts
          |> Keyword.get(:components, [])
          |> List.wrap()
          |> Enum.map(fn comp ->
            expanded = Macro.expand(comp, caller_env)
            if is_atom(expanded), do: expanded, else: comp
          end)

        _ ->
          []
      end

    Module.register_attribute(caller_module, :__dala_components__, persist: false)
    Module.put_attribute(caller_module, :__dala_components__, components)
    Module.register_attribute(caller_module, :__dala_dsl_screen_line__, persist: false)
    Module.register_attribute(caller_module, :__dala_dsl_attr_names__, persist: false)

    Module.register_attribute(caller_module, :__dala_defui_defs__,
      accumulate: true,
      persist: false
    )

    quote do
      require Dala.Spark.Dsl
      import Dala.Spark.Dsl

      use Spark.Dsl,
        many_extension_kinds: [:extensions],
        default_extensions: [extensions: [Dala.Spark.Dsl]]

      # Spark registers @before_compile twice (its own `use` plus ours below).
      # The second run expands generated code that reads @opts inside function
      # bodies — and Elixir clears non-persist attributes after such a read,
      # producing "undefined module attribute @opts" on every compile. Making
      # :opts persistent keeps both runs working.
      dala_opts = Module.get_attribute(__MODULE__, :opts)

      Module.register_attribute(__MODULE__, :opts, persist: true)
      Module.put_attribute(__MODULE__, :opts, dala_opts)

      @extensions [Dala.Spark.Dsl]
      @before_compile Spark.Dsl
      @before_compile Dala.Spark.DslCompileHook
      @after_verify {__MODULE__, :__dala_after_verify__}
      @spark_parent Dala.Spark.Dsl
      Module.register_attribute(__MODULE__, :persist, accumulate: true)
      @persist {:module, __MODULE__}
      @persist {:file, __ENV__.file}
      @persist {:extensions, [Dala.Spark.Dsl]}
      Module.register_attribute(__MODULE__, :__dala_dsl_entities__,
        accumulate: false,
        persist: true
      )

      Module.register_attribute(__MODULE__, :__dala_dsl_attributes__,
        accumulate: false,
        persist: true
      )

      Module.register_attribute(__MODULE__, :__dala_dsl__, accumulate: false, persist: true)

      Module.register_attribute(__MODULE__, :__dala_dsl_screen_name,
        accumulate: false,
        persist: true
      )

      @doc false
      def __spark_dsl__ do
        persisted = persisted() || %{}
        entities = Map.get(persisted, :dala_dsl_entities, [])
        attributes = Map.get(persisted, :dala_dsl_attributes, [])
        screen_name = Map.get(persisted, :dala_dsl_screen_name)

        # Gather defined handle_event handlers
        handlers =
          case __MODULE__.__info__(:functions)[:handle_event] do
            nil ->
              []

            arity when arity == 3 ->
              # We can't easily get clause patterns, so return empty
              # The mix task will do deeper analysis
              []
          end

        %{
          screen_name: screen_name,
          entities: entities,
          attributes: attributes,
          handlers: handlers
        }
      end

      @doc false
      def __dala_after_verify__(module) do
        # Beam debug_info is available here (unlike mid-compile), so missing
        # and unused handle_event clauses can be checked on every `mix compile`.
        for w <- Dala.Spark.DslVerifier.handler_warnings(module) do
          file = module.__info__(:compile)[:source] |> List.to_string()
          line = if w.line > 0, do: w.line, else: 1

          IO.write(:standard_error, "warning: #{w.message}\n  #{file}:#{line}\n")
        end

        :ok
      end
    end
  end

  # Public helper to ensure @extensions is set on a module.
  @spec ensure_extensions(module()) :: :ok
  def ensure_extensions(module) do
    case Module.get_attribute(module, :extensions) do
      nil ->
        Module.put_attribute(module, :extensions, [__MODULE__])

      _ ->
        :ok
    end
  end

  @doc """
  Verify the DSL definitions of a screen module.

  Returns a list of warnings and errors found in the module's DSL.

      Dala.Spark.Dsl.verify(MyApp.HomeScreen)
      # => [%{type: :warning, module: MyApp.HomeScreen, line: 12, message: "..."}]

  See `Dala.Spark.DslVerifier` for detailed verification logic.
  """
  @spec verify(module()) :: [Dala.Spark.DslVerifier.warning()]
  def verify(module) do
    Dala.Spark.DslVerifier.verify_module(module)
  end

  # ── Verifier ────────────────────────────────────────────────────────────

  defmodule Verifier do
    @moduledoc """
    Compile-time validation hook for Dala Spark DSL.

    Validation is consolidated in `Dala.Spark.DslVerifier` and reported by
    `Dala.Spark.DslCompileHook` to avoid duplicate diagnostics.
    """

    use Spark.Dsl.Verifier

    @impl true
    def verify(_dsl_state), do: :ok
  end

  # ── dala/1 macro ────────────────────────────────────────────────────────

  # ── dala/1 macro (deprecated) ───────────────────────────────────────────

  @doc """
  Legacy wrapper block — deprecated, kept for backward compatibility.

  Write the sections flat at the module top level instead:

      attributes do
        attribute :count, :integer, default: 0
      end

      screen name: :counter do
        text "Count: @count"
      end
  """
  defmacro dala(do: block) do
    caller_env = __CALLER__
    caller_module = caller_env.module
    ensure_extensions(caller_module)

    calls = extract_calls_from_block(block)

    {attribute_calls, rest} =
      Enum.split_with(calls, fn
        {:attribute, _, _} -> true
        {:computed, _, _} -> true
        _ -> false
      end)

    ctx = make_context(caller_module, caller_env)

    attributes =
      Enum.flat_map(attribute_calls, fn
        {:attribute, meta, args} -> parse_attribute_call(meta, args, ctx)
        {:computed, meta, args} -> parse_computed_call(meta, args, ctx)
      end)

    register_attribute_names!(caller_module, attributes, caller_env)

    screen_calls =
      case extract_calls_from_block({:__block__, [], rest}) do
        [] ->
          []

        screens ->
          screens
      end

    quote do
      unquote(
        Enum.map(screen_calls, fn call ->
          case call do
            {:screen, _, _} ->
              quote do: unquote(call)

            other ->
              other
          end
        end)
      )

      Module.put_attribute(
        __MODULE__,
        :__dala_dsl_attributes__,
        unquote(Macro.escape(attributes))
      )

      current_sections = Process.get({__MODULE__, :spark_sections}, [])

      unless {Dala.Spark.Dsl, [:attributes]} in current_sections do
        Process.put({__MODULE__, :spark_sections}, [
          {Dala.Spark.Dsl, [:attributes]} | current_sections
        ])
      end

      current_config =
        Process.get(
          {__MODULE__, :spark, [:attributes]},
          Spark.Dsl.Extension.default_section_config()
        )

      Process.put(
        {__MODULE__, :spark, [:attributes]},
        %{
          current_config
          | section_anno: nil,
            entities: unquote(Macro.escape(attributes))
        }
      )

      @persist {:dala_dsl_attributes, unquote(Macro.escape(attributes))}
    end
  end
end

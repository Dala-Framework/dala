defmodule Dala.Spark.DslVerifier do
  @moduledoc """
  Comprehensive DSL verification for Dala screen modules.

  Validates user-defined screens against the component registry and
  reports warnings/errors for:
  - Unknown component types
  - Invalid prop names
  - Missing required props
  - Event handler props that are not atoms
  - Invalid attribute types
  - Missing handle_event/3 for declared event handlers
  - Children placed inside leaf components
  - Invalid variant values
  - Deprecated prop usage
  """

  @type warning :: %{
          required(:type) => :error | :warning | :info,
          required(:module) => atom(),
          required(:line) => non_neg_integer(),
          required(:message) => String.t(),
          optional(:file) => String.t() | nil,
          optional(:screen) => atom() | nil,
          optional(:path) => String.t() | nil,
          optional(:hint) => String.t() | nil,
          optional(:construct) => String.t() | nil
        }

  @doc """
  Verify a single screen module's DSL definition.

  Returns a list of warnings/errors found.
  """
  @spec verify_module(module()) :: [warning()]
  def verify_module(module) when is_atom(module) do
    with {:module, _} <- Code.ensure_loaded(module),
         true <- function_exported?(module, :__spark_dsl__, 0) do
      do_verify(module)
    else
      _ ->
        [
          %{
            type: :warning,
            module: module,
            line: 0,
            message:
              "Module #{inspect(module)} does not appear to be a Dala screen (no __spark_dsl__ info)"
          }
        ]
    end
  end

  def verify_module(module) do
    [
      %{
        type: :error,
        module: module,
        line: 0,
        message: "Module #{inspect(module)} is not loaded or does not exist"
      }
    ]
  end

  defp do_verify(module) do
    dsl_info = module.__spark_dsl__()
    entities = Map.get(dsl_info, :entities, [])
    attributes = Map.get(dsl_info, :attributes, [])

    # Clause heads come from the compiled beam. Modules without one (e.g.
    # defmodules inside test files) get :not_available — flagging their
    # handlers as missing would be pure noise.
    handlers =
      if beam_available?(module), do: defined_handlers(module), else: :not_available

    ctx = diagnostic_context(module)

    attr_warnings = verify_attributes(module, attributes, ctx)
    entity_warnings = verify_entities(module, entities, ctx)
    handler_warnings = verify_handlers(module, entities, handlers, ctx)

    attr_warnings ++ entity_warnings ++ handler_warnings
  end

  defp beam_available?(module) do
    case :code.which(module) do
      path when is_list(path) -> File.exists?(List.to_string(path))
      _ -> false
    end
  end

  defp diagnostic_context(module) do
    %{
      module: module,
      screen: screen_name(module),
      file: module_source(module),
      path: nil
    }
  end

  defp module_source(module) when is_atom(module) do
    with true <- function_exported?(module, :module_info, 1),
         info when is_list(info) <- module.module_info(:compile),
         source when not is_nil(source) <- Keyword.get(info, :source) do
      List.to_string(source)
    else
      _ -> nil
    end
  rescue
    _ -> nil
  end

  defp module_source(_), do: nil

  defp screen_name(module) when is_atom(module) do
    cond do
      function_exported?(module, :__dala_screen_name__, 0) ->
        module.__dala_screen_name__()

      function_exported?(module, :spark_dsl_config, 0) ->
        Spark.Dsl.Extension.get_persisted(module, :__dala_dsl_screen_name, nil) ||
          Spark.Dsl.Extension.get_opt(module, [:screen], :name, nil)

      true ->
        nil
    end
  rescue
    _ -> nil
  end

  defp screen_name(_), do: nil

  @doc false
  @spec enrich_warning(warning(), map()) :: warning()
  def enrich_warning(warning, ctx) when is_map(warning) and is_map(ctx) do
    warning
    |> Map.put_new(:module, Map.get(ctx, :module))
    |> Map.put_new(:screen, Map.get(ctx, :screen))
    |> Map.put_new(:file, Map.get(ctx, :file))
    |> Map.put_new(:path, Map.get(ctx, :path))
    |> Map.put_new(:hint, nil)
    |> Map.put_new(:construct, nil)
  end

  def enrich_warning(warning, _ctx), do: warning

  defp diag(attrs, ctx) when is_map(attrs) and is_map(ctx) do
    ctx
    |> Map.merge(%{type: :warning, line: 0, message: ""})
    |> Map.merge(attrs)
    |> Map.put_new(:hint, nil)
    |> Map.put_new(:construct, nil)
  end

  @doc """
  Event names handled by `handle_event/3` clauses in `module`.

  Reads the module's compiled debug_info, so it works for fully-compiled
  modules (runtime verification, `mix dala.verify`). Returns `[]` when the
  beam or debug info is unavailable — e.g. from inside the compile hook,
  where only missing-handler checks are possible.
  """
  @spec defined_handlers(module()) :: [atom()]
  def defined_handlers(module) do
    with path when is_list(path) <- :code.which(module),
         {:ok, bin} <- File.read(List.to_string(path)),
         {:ok, {_m, [abstract_code: {:raw_abstract_v1, forms}]}} <-
           :beam_lib.chunks(bin, [:abstract_code]) do
      forms
      |> Enum.flat_map(fn
        {:function, _anno, :handle_event, 3, clauses} ->
          clauses
          |> Enum.map(fn {:clause, _a2, [pattern | _args], _guards, _body} ->
            event_name_from_pattern(pattern)
          end)
          |> Enum.reject(&is_nil/1)

        {:function, _anno, :handle_event, 4, clauses} ->
          clauses
          |> Enum.map(fn {:clause, _a2, args, _guards, _body} ->
            event_name_from_arity4_pattern(args)
          end)
          |> Enum.reject(&is_nil/1)

        _ ->
          []
      end)
      |> Enum.uniq()
    else
      _ -> []
    end
  end

  # Extracts the logical event tag from a handle_event/3 clause head.
  # Handles plain `:save` atoms as well as tuple events such as
  # `{:change, :volume, value}` or `{:tap, {:list, id, :select, index}}`.
  defp event_name_from_pattern({:atom, _anno, name}) when is_atom(name), do: name

  defp event_name_from_pattern({:tuple, _anno, elems}) do
    case elems do
      [{:atom, _, :tap}, {:tuple, _, [{:atom, _, :list}, _, {:atom, _, :select} | _]} | _] ->
        :select

      [{:atom, _, kind}, {:atom, _, tag} | _]
      when kind in [
             :change,
             :tap,
             :select,
             :focus,
             :blur,
             :submit,
             :action,
             :swipe,
             :long_press,
             :double_tap
           ] and
             is_atom(tag) ->
        tag

      [{:atom, _, kind} | _]
      when kind in [:select, :action, :back] ->
        kind

      [{:atom, _, name} | _] when is_atom(name) ->
        name

      _ ->
        nil
    end
  end

  defp event_name_from_pattern(_), do: nil

  # Canonical 4-arity: handle_event(%Address{id: :name}, kind, payload, socket)
  defp event_name_from_arity4_pattern([addr_pattern | _rest]) do
    event_name_from_address_pattern(addr_pattern)
  end

  defp event_name_from_arity4_pattern(_), do: nil

  defp event_name_from_address_pattern({:map, _anno, fields}) when is_list(fields) do
    Enum.find_value(fields, fn
      {:map_field_exact, _, {:atom, _, :id}, {:atom, _, name}} when is_atom(name) -> name
      _ -> nil
    end)
  end

  defp event_name_from_address_pattern({:match, _, left, right}) do
    event_name_from_address_pattern(left) || event_name_from_address_pattern(right)
  end

  defp event_name_from_address_pattern(_), do: nil

  # ── Attribute verification ──────────────────────────────────────────────────

  @valid_attr_types [:integer, :string, :boolean, :float, :atom, :list, :map]

  defp verify_attributes(module, attributes, ctx) do
    ctx = ctx || diagnostic_context(module)
    valid_types = @valid_attr_types

    Enum.flat_map(attributes, fn attr ->
      name = Map.get(attr, :name, :unknown)
      type = Map.get(attr, :type, nil)
      line = Map.get(attr, :line, 0)

      cond do
        Map.has_key?(attr, :fun) ->
          []

        type == nil ->
          [
            diag(
              %{
                type: :error,
                module: module,
                line: line,
                path: "attribute #{inspect(name)}",
                construct: "attribute #{inspect(name)}",
                hint: "Declare a type, e.g. `attribute #{inspect(name)}, :string`.",
                message: "Attribute #{inspect(name)} is missing a type declaration"
              },
              ctx
            )
          ]

        type not in valid_types ->
          [
            diag(
              %{
                type: :error,
                module: module,
                line: line,
                path: "attribute #{inspect(name)}",
                construct: "attribute #{inspect(name)} type #{inspect(type)}",
                hint: "Use one of: #{Enum.map_join(valid_types, ", ", &inspect/1)}.",
                message:
                  "Attribute #{inspect(name)} has invalid type #{inspect(type)}. Valid types: #{Enum.map_join(valid_types, ", ", &inspect/1)}"
              },
              ctx
            )
          ]

        true ->
          []
      end
    end)
  end

  # ── Entity (component) verification ─────────────────────────────────────────

  defp verify_entities(module, entities, ctx, path \\ "screen") do
    ctx = ctx || diagnostic_context(module)

    entities
    |> List.wrap()
    |> Enum.with_index()
    |> Enum.flat_map(fn {entity, idx} ->
      verify_entity(module, entity, ctx, path, idx)
    end)
  end

  # Extract type, props, children, and line from an entity.
  # Entities can be either maps (from raw data verification) or structs (from persisted DSL data).
  defp extract_entity_info(entity) when is_map(entity) do
    case entity do
      %{type: :unknown_component} = marker ->
        line =
          case Map.get(marker, :line) do
            l when is_integer(l) and l > 0 -> l
            _ -> extract_line(marker)
          end

        {:unknown_component, %{name: Map.get(marker, :name)}, [], line}

      %{type: type} when is_atom(type) ->
        # Map-based entity (from raw data verification)
        {type, Map.get(entity, :props, %{}), Map.get(entity, :children, []),
         Map.get(entity, :line, 0)}

      %{__struct__: struct_module} ->
        # DSL struct (e.g., %Dala.Spark.Dsl.Column{...})
        # Extract component type from struct module name. Macro.underscore/1
        # keeps multi-word names intact (TextField → :text_field); a plain
        # downcase would mangle them (:textfield).
        type =
          struct_module
          |> Module.split()
          |> List.last()
          |> Macro.underscore()
          |> String.to_atom()

        props = Map.drop(entity, [:__spark_metadata__, :children, :__struct__])
        children = Map.get(entity, :children, [])
        line = extract_line(entity)
        {type, props, children, line}

      _ ->
        {:unknown, %{}, [], 0}
    end
  end

  defp extract_line(%{__spark_metadata__: %{anno: [{:line, line} | _]}}) when is_integer(line),
    do: line

  defp extract_line(%{__spark_metadata__: %{anno: line}}) when is_integer(line), do: line
  defp extract_line(%{__spark_metadata__: %{line: line}}) when is_integer(line), do: line
  defp extract_line(_), do: 0

  defp verify_entity(module, entity, ctx, parent_path, idx) do
    {type, props, children, line} = extract_entity_info(entity)
    here = entity_path(parent_path, type, idx, props)

    component = Dala.Ui.Component.get(type)

    cond do
      # Pseudo-entities with no registry entry to check. `:component` (defui)
      # bodies are verified where they are parsed, not here.
      type in [:conditional, :list_render, :for, :component] ->
        child_warnings = verify_entities(module, children, ctx, here)

        branch_warnings =
          case entity do
            %{then_children: then_c, else_children: else_c} ->
              verify_entities(module, then_c, ctx, here <> " > then") ++
                verify_entities(module, else_c, ctx, here <> " > else")

            _ ->
              []
          end

        prop_warnings = []

        prop_warnings ++ child_warnings ++ branch_warnings

      type == :unknown_component ->
        name = props[:name]
        suggestion = closest_match(name, known_component_names())

        [
          diag(
            %{
              type: :error,
              module: module,
              line: line,
              path: here,
              construct: "component #{inspect(name)}",
              hint: unknown_component_hint(suggestion),
              message:
                "Unknown component #{inspect(name)} at #{here}.#{suggestion_suffix(suggestion)} Run `mix dala.verify --components` to see all available components."
            },
            ctx
          )
        ]

      component == nil ->
        suggestion = closest_match(type, known_component_names())

        [
          diag(
            %{
              type: :error,
              module: module,
              line: line,
              path: here,
              construct: "component :#{type}",
              hint: unknown_component_hint(suggestion),
              message:
                "Unknown component type :#{type} at #{here}.#{suggestion_suffix(suggestion)} Run `mix dala.verify --components` to see all available components."
            },
            ctx
          )
        ]

      component.category == :leaf and children != [] ->
        [
          diag(
            %{
              type: :error,
              module: module,
              line: line,
              path: here,
              construct: "leaf component :#{type} with children",
              hint:
                "Remove nested content or use a container component (column/row/box/scroll/etc.).",
              message:
                "Leaf component :#{type} at #{here} does not accept children. Remove nested content or use a container component."
            },
            ctx
          )
        ]

      true ->
        prop_warnings = verify_props(module, type, props, component, line, ctx, here)
        child_warnings = verify_entities(module, children, ctx, here)
        prop_warnings ++ child_warnings
    end
  end

  defp entity_path(parent_path, type, _idx, _props) when is_binary(parent_path) do
    label = entity_label(type)
    if parent_path == "screen", do: "screen > #{label}", else: parent_path <> " > " <> label
  end

  defp entity_label(:unknown_component), do: "unknown_component"
  defp entity_label(type) when is_atom(type), do: "#{type}"
  defp entity_label(type), do: inspect(type)

  defp known_component_names, do: Dala.Ui.Component.components() |> Map.keys()
  defp suggestion_suffix(nil), do: ""
  defp suggestion_suffix(s), do: " Did you mean :#{s}?"

  defp unknown_component_hint(nil),
    do: "Run `mix dala.verify --components` to list valid components."

  defp unknown_component_hint(s),
    do: "Did you mean :#{s}? Run `mix dala.verify --components` to list valid components."

  @event_handler_props [
    :on_tap,
    :on_long_press,
    :on_double_tap,
    :on_swipe,
    :on_swipe_left,
    :on_swipe_right,
    :on_swipe_up,
    :on_swipe_down,
    :on_press,
    :on_change,
    :on_toggle,
    :on_focus,
    :on_blur,
    :on_submit,
    :on_compose,
    :on_refresh,
    :on_end_reached,
    :on_scroll,
    :on_dismiss,
    :on_tab_select,
    :on_select,
    :on_action,
    :on_remove,
    :on_leading,
    :on_page_change,
    :on_error,
    :on_load
  ]

  @doc false
  @spec event_handler_props() :: [atom()]
  def event_handler_props, do: @event_handler_props

  @doc false
  @spec valid_attribute_types() :: [atom()]
  def valid_attribute_types, do: @valid_attr_types

  defp verify_props(module, type, props, component, line, ctx, path) do
    valid_props = component.props

    unknown =
      Enum.flat_map(props, fn
        {key, _value} when is_atom(key) ->
          if key in valid_props or key == :__spark_metadata__ do
            []
          else
            suggestion = find_closest_match(key, valid_props)

            hint =
              if suggestion,
                do: "Did you mean :#{suggestion}?",
                else: "Valid props: #{Enum.map_join(valid_props, ", ", &inspect/1)}"

            [
              diag(
                %{
                  type: :warning,
                  module: module,
                  line: line,
                  path: path,
                  construct: ":#{type} prop #{inspect(key)}",
                  hint: hint,
                  message:
                    "Unknown prop #{inspect(key)} on :#{type} at #{path}.#{if(suggestion, do: " Did you mean :#{suggestion}?", else: "")} Valid props: #{Enum.map_join(valid_props, ", ", &inspect/1)}"
                },
                ctx
              )
            ]
          end

        {key, _value} ->
          [
            diag(
              %{
                type: :warning,
                module: module,
                line: line,
                path: path,
                construct: ":#{type} prop key #{inspect(key)}",
                hint: "Use atom keys for component props.",
                message:
                  "Prop key #{inspect(key)} on :#{type} at #{path} should be an atom, got: #{inspect(key)}"
              },
              ctx
            )
          ]
      end)

    event_errors =
      Enum.flat_map(props, fn
        {key, value} when is_atom(key) and key in @event_handler_props ->
          if is_nil(value) or is_atom(value) or match?({_, _}, value) do
            []
          else
            [
              diag(
                %{
                  type: :error,
                  module: module,
                  line: line,
                  path: path,
                  construct: ":#{type} #{inspect(key)} handler",
                  hint:
                    "Use an atom handler name like #{inspect(key)}: :my_handler, or a {pid, :tag} tuple.",
                  message:
                    "Event handler #{inspect(key)} on :#{type} at #{path} must be an atom (e.g. :my_handler) or a {pid, :tag} tuple, got: #{inspect(value)}"
                },
                ctx
              )
            ]
          end

        _ ->
          []
      end)

    variant_warnings = verify_variant(module, type, props, component, line, ctx, path)

    unknown ++ event_errors ++ variant_warnings
  end

  defp verify_variant(module, :text, props, _component, line, ctx, path) do
    case Map.get(props, :variant) do
      nil ->
        []

      variant when is_atom(variant) ->
        valid = text_variants()

        if variant in valid do
          []
        else
          [
            diag(
              %{
                type: :warning,
                module: module,
                line: line,
                path: path,
                construct: ":text variant #{inspect(variant)}",
                hint: "Use one of: #{Enum.map_join(valid, ", ", &inspect/1)}.",
                message:
                  "Invalid variant #{inspect(variant)} on :text at #{path}. Valid variants: #{Enum.map_join(valid, ", ", &inspect/1)}"
              },
              ctx
            )
          ]
        end

      variant ->
        [
          diag(
            %{
              type: :error,
              module: module,
              line: line,
              path: path,
              construct: ":text variant",
              hint: "Use an atom variant, e.g. variant: :heading.",
              message: "Variant on :text at #{path} must be an atom, got: #{inspect(variant)}"
            },
            ctx
          )
        ]
    end
  end

  defp verify_variant(_module, _, _, _, _line, _ctx, _path), do: []

  # Valid text variants come straight from the Widgets variant presets so this
  # never drifts from the runtime implementation.
  defp text_variants do
    Dala.Ui.Widgets.variant_presets() |> Map.keys()
  end

  # ── Handler verification ────────────────────────────────────────────────────

  @doc """
  Missing / unused `handle_event` warnings for a compiled module.

  Used by the `@after_verify` hook so a typo'd `on_tap` surfaces during
  `mix compile` instead of as a runtime crash or a manual `mix dala.verify`.
  Returns [] when the module or its beam is unavailable.
  """
  @spec handler_warnings(module()) :: [warning()]
  def handler_warnings(module) do
    with {:module, _} <- Code.ensure_loaded(module),
         true <- function_exported?(module, :__spark_dsl__, 0),
         true <- beam_available?(module) do
      info = module.__spark_dsl__()
      entities = Map.get(info, :entities, [])
      verify_handlers(module, entities, defined_handlers(module), diagnostic_context(module))
    else
      _ -> []
    end
  end

  defp verify_handlers(module, entities, defined_handlers, ctx)

  # Compile-time hook passes :not_available — handle_event clause heads aren't
  # knowable mid-compilation, so neither missing nor unused checks can run.
  # They run at runtime verification (`mix dala.verify`, verify_module/1).
  defp verify_handlers(_module, _entities, :not_available, _ctx), do: []

  defp verify_handlers(module, entities, defined_handlers, ctx) do
    ctx = ctx || diagnostic_context(module)
    declared = collect_all_handler_refs(module, entities)

    undeclared =
      Enum.filter(declared, fn {handler, _line} ->
        not Enum.any?(defined_handlers, fn
          %{name: name} -> name == handler
          name when is_atom(name) -> name == handler
          _ -> false
        end)
      end)

    missing_warnings =
      Enum.map(undeclared, fn {handler, line} ->
        refs = handler_reference_paths(entities, handler)

        location_hint =
          case refs do
            [] -> ""
            paths -> " Referenced at: " <> Enum.join(paths, "; ") <> "."
          end

        diag(
          %{
            type: :warning,
            module: module,
            line: line,
            path: List.first(refs),
            construct: "event handler #{inspect(handler)}",
            hint:
              "Add `def handle_event(#{inspect(handler)}, _params, socket)` (or 4-arity) in #{inspect(module)}.",
            message:
              "Event handler #{inspect(handler)} is referenced in the UI tree but no handle_event(#{inspect(handler)}, _, _) clause is defined in #{inspect(module)}.#{location_hint}"
          },
          ctx
        )
      end)

    # Inverse check: handlers defined but never referenced from the tree are
    # usually dead code or a typo'd on_tap. Screens that build their UI in a
    # manual render/1 (no DSL entities) cannot be checked this way.
    referenced_names = MapSet.new(declared, fn {h, _} -> h end)

    unused_warnings =
      if entities == [] do
        []
      else
        defined_handlers
        |> Enum.map(fn
          %{name: name} -> name
          name when is_atom(name) -> name
        end)
        |> Enum.reject(&(&1 in referenced_names))
        |> Enum.map(fn handler ->
          diag(
            %{
              type: :info,
              module: module,
              line: 0,
              construct: "event handler #{inspect(handler)}",
              hint:
                "Remove the unused handler or reference #{inspect(handler)} from a DSL event prop.",
              message:
                "handle_event(#{inspect(handler)}, _, _) is defined in #{inspect(module)} but never referenced from the UI tree"
            },
            ctx
          )
        end)
      end

    missing_warnings ++ unused_warnings
  end

  defp handler_reference_paths(entities, handler) do
    entities
    |> collect_handler_reference_paths("screen", handler)
    |> Enum.uniq()
  end

  defp collect_handler_reference_paths(entities, parent_path, handler) when is_list(entities) do
    entities
    |> Enum.with_index()
    |> Enum.flat_map(fn {entity, idx} ->
      {type, props, _children, _line} = extract_entity_info(entity)
      here = entity_path(parent_path, type, idx, props)

      local =
        if Enum.any?(collect_entity_event_handlers(entity), fn {h, _line} -> h == handler end) do
          [here]
        else
          []
        end

      local ++ collect_handler_reference_paths(entity_children(entity), here, handler)
    end)
  end

  defp collect_handler_reference_paths(_entities, _parent_path, _handler), do: []

  @doc """
  Collect `{handler_atom, line}` references from a parsed DSL entity tree.

  Public so `defui` and shared component modules can publish handler metadata
  for compile-time handler verification.
  """
  @spec collect_event_handlers_from_entities([map()]) :: [{atom(), non_neg_integer()}]
  def collect_event_handlers_from_entities(entities), do: collect_event_handlers(entities)

  defp collect_all_handler_refs(module, entities) do
    base = collect_event_handlers(entities)

    local_refs =
      case local_defui_metadata(module) do
        defs when map_size(defs) > 0 ->
          called = collect_component_calls(entities)

          for call <- called,
              call.module in [nil, :local],
              {:ok, entry} <- [Map.fetch(defs, call.name)],
              handler <- entry.handlers do
            handler
          end

        _ ->
          []
      end

    (base ++ local_refs) |> Enum.uniq() |> Enum.sort()
  end

  defp local_defui_metadata(module) when is_atom(module) do
    if function_exported?(module, :__dala_defui__, 0) do
      module.__dala_defui__()
      |> Map.new(fn entry ->
        entry =
          if is_map(entry) do
            entry
          else
            %{name: elem(entry, 0), arity: elem(entry, 1), handlers: []}
          end

        {Map.get(entry, :name), %{entry | handlers: Map.get(entry, :handlers, [])}}
      end)
    else
      %{}
    end
  rescue
    _ -> %{}
  end

  defp local_defui_metadata(_), do: %{}

  defp collect_component_calls(entities) when is_list(entities) do
    Enum.flat_map(entities, fn entity ->
      own =
        case entity do
          %{type: :component, name: name} ->
            [%{name: name, module: Map.get(entity, :module), line: entity_line(entity)}]

          _ ->
            []
        end

      own ++ collect_component_calls(entity_children(entity))
    end)
  end

  defp collect_component_calls(_), do: []

  defp collect_event_handlers(entities) when is_list(entities) do
    entities
    |> Enum.flat_map(fn entity ->
      entity
      |> collect_entity_event_handlers()
      |> Kernel.++(collect_event_handlers(entity_children(entity)))
    end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp collect_event_handlers(_), do: []

  defp collect_entity_event_handlers(entity) do
    props = entity_props(entity)
    line = entity_line(entity)

    from_props =
      Enum.flat_map(props, fn
        {key, value} when is_atom(key) and key in @event_handler_props ->
          case value do
            v when is_atom(v) and not is_nil(v) ->
              [{v, line}]

            {first, _second} when is_atom(first) and not is_nil(first) ->
              [{first, line}]

            {_first, second} when is_atom(second) and not is_nil(second) ->
              [{second, line}]

            _ ->
              []
          end

        _ ->
          []
      end)

    from_component =
      case entity do
        %{handlers: handlers} when is_list(handlers) -> handlers
        _ -> []
      end

    from_props ++ from_component
  end

  defp entity_line(%{line: line}) when is_integer(line) and line > 0, do: line
  defp entity_line(entity), do: extract_line(entity)

  # Struct-based DSL entities carry their props as struct fields (no :props key).
  # Map.drop keeps :__struct__ — leaving it makes the result still a struct,
  # which breaks Enum later.
  defp entity_props(%{__struct__: struct_module} = entity) when is_atom(struct_module),
    do: Map.drop(entity, [:__struct__, :__spark_metadata__, :children])

  defp entity_props(%{props: props}) when is_map(props), do: props
  defp entity_props(_), do: %{}

  defp entity_children(entity) when is_map(entity) do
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

  defp entity_children(_), do: []

  # ── Fuzzy match for typo suggestions ────────────────────────────────────────

  @doc """
  Suggest the closest valid prop for a mistyped key, or nil when nothing is
  close enough. Shared by the runtime verifier and the DSL's parse-time
  prop validation.
  """
  @spec closest_match(atom(), [atom()]) :: atom() | nil
  def closest_match(key, valid_props) do
    key_str = Atom.to_string(key)

    # "weight" vs "font_weight": Jaro alone drops below threshold on big length
    # gaps, but a whole-key substring hit is an unambiguous suggestion.
    substring_hit =
      valid_props
      |> Enum.filter(fn prop ->
        prop_str = Atom.to_string(prop)
        prop_str != key_str and String.contains?(prop_str, key_str)
      end)
      |> Enum.min_by(&byte_size(Atom.to_string(&1)), fn -> nil end)

    if substring_hit do
      substring_hit
    else
      valid_props
      |> Enum.map(fn prop ->
        {prop, String.jaro_distance(key_str, Atom.to_string(prop))}
      end)
      |> Enum.filter(fn {_, distance} -> distance > 0.7 end)
      |> Enum.sort_by(fn {_, distance} -> distance end, :desc)
      |> Enum.max_by(fn {prop, distance} ->
        # Prefer prefix matches ("gsp" → "gap") over pure Jaro distance
        bonus = if String.starts_with?(Atom.to_string(prop), key_str), do: 0.1, else: 0.0
        distance + bonus
      end)
      |> elem(0)
    end
  rescue
    _ -> nil
  end

  defp find_closest_match(key, valid_props), do: closest_match(key, valid_props)

  # ── Raw data verification (for compile-time hook) ──────────────────────────

  @doc """
  Verify a Spark DSL state (used by the Spark extension verifier).
  """
  @spec verify_dsl_state(map()) :: [warning()]
  def verify_dsl_state(dsl_state) do
    entities = Spark.Dsl.Transformer.get_entities(dsl_state, [:screen])
    attributes = Spark.Dsl.Transformer.get_entities(dsl_state, [:attributes])
    module = Spark.Dsl.Transformer.get_persisted(dsl_state, :module)
    verify_from_raw(module, entities, attributes, :not_available)
  end

  @doc """
  Verify DSL from raw entity/attribute/handler data (used by compile-time hook).
  """
  @spec verify_from_raw(module(), [map()], [map()], [map()]) :: [warning()]
  def verify_from_raw(module, entities, attributes, handlers) do
    ctx = diagnostic_context(module)
    attr_warnings = verify_attributes(module, attributes, ctx)
    entity_warnings = verify_entities(module, entities, ctx)
    handler_warnings = verify_handlers(module, entities, handlers, ctx)

    attr_warnings ++ entity_warnings ++ handler_warnings
  end

  # ── Formatting ──────────────────────────────────────────────────────────────

  @doc """
  Format a single diagnostic as actionable human-readable text.
  """
  @spec format_diagnostic(warning()) :: String.t()
  def format_diagnostic(w) do
    severity = severity_label(w.type)
    location = format_location(w)
    screen = if w[:screen], do: "screen #{inspect(w[:screen])}", else: nil
    module = if w[:module], do: "module #{inspect(w[:module])}", else: nil
    header_bits = Enum.reject([severity, module, screen, location], &is_nil/1)

    details =
      [
        if(w[:path], do: "path: #{w[:path]}"),
        "message: #{w.message}",
        if(w[:hint], do: "hint: #{w[:hint]}")
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.join("\n  ")

    Enum.join(header_bits, " | ") <> "\n  " <> details
  end

  @doc """
  Format a list of warnings into a human-readable report.
  """
  @spec format_report([warning()]) :: String.t()
  def format_report(warnings) do
    errors = Enum.filter(warnings, &(&1.type == :error))
    warns = Enum.filter(warnings, &(&1.type == :warning))
    infos = Enum.filter(warnings, &(&1.type == :info))

    header = """
    ╔══════════════════════════════════════════════════════════════╗
    ║              Dala DSL Verification Report                    ║
    ╚══════════════════════════════════════════════════════════════╝
    """

    summary =
      "\n  Found #{length(errors)} error(s), #{length(warns)} warning(s), #{length(infos)} info message(s)\n"

    sections =
      [
        format_section("Errors", errors),
        format_section("Warnings", warns),
        format_section("Info", infos)
      ]
      |> Enum.reject(&is_nil/1)

    if sections == [] do
      header <> "\n  ✓ No issues found. All DSL definitions look correct.\n"
    else
      header <> summary <> Enum.join(sections, "\n")
    end
  end

  defp format_section(_title, []), do: nil

  defp format_section(title, items) do
    formatted =
      items
      |> Enum.sort_by(&{inspect(&1.module), &1[:file] || "", &1.line || 0, &1[:path] || ""})
      |> Enum.map_join("\n\n", fn w ->
        "  " <> String.replace(format_diagnostic(w), "\n", "\n  ")
      end)

    "\n  #{title} (#{length(items)})\n\n#{formatted}"
  end

  defp severity_label(:error), do: "ERROR"
  defp severity_label(:warning), do: "WARNING"
  defp severity_label(:info), do: "INFO"
  defp severity_label(_), do: "ISSUE"

  defp format_location(w) do
    file = w[:file]
    line = w[:line] || 0

    cond do
      is_binary(file) and line > 0 -> "#{file}:#{line}"
      is_binary(file) -> file
      line > 0 -> "line #{line}"
      true -> "location unknown"
    end
  end

  @doc """
  Print warnings to the Mix shell with appropriate coloring.
  """
  @spec print_warnings([warning()]) :: :ok
  def print_warnings(warnings) do
    errors = Enum.filter(warnings, &(&1.type == :error))
    warns = Enum.filter(warnings, &(&1.type == :warning))

    Enum.each(warnings, fn w ->
      prefix =
        case w.type do
          :error -> "  ✗ "
          :warning -> "  ⚠ "
          :info -> "  ℹ "
        end

      location = format_location(w)
      screen = if w[:screen], do: " screen=#{inspect(w[:screen])}", else: ""
      path = if w[:path], do: " path=#{w[:path]}", else: ""
      hint = if w[:hint], do: "\n    hint: #{w[:hint]}", else: ""

      Mix.shell().info(
        "#{prefix}[#{severity_label(w.type)}] #{inspect(w.module)}#{screen} (#{location})#{path}\n    #{w.message}#{hint}"
      )
    end)

    if length(errors) > 0 do
      Mix.shell().error(
        "\n  #{length(errors)} DSL error(s) found. Run `mix dala.verify --dsl` for details."
      )
    end

    if length(warns) > 0 do
      Mix.shell().info("\n  #{length(warns)} DSL warning(s) found.")
    end

    :ok
  end
end

# Design

## Context

See `proposal.md` for motivation. The DSL parser (`lib/dala/spark/dsl.ex`) converts prop/condition AST into IR markers (`{:dala_ref, ...}`, `{:loop_ref, ...}`, `{:defui_arg, ...}`, `{:op, op, args}`, `{:map_ir, ...}`) and keeps `compute/1` fn AST as-is. `Dala.Spark.Transformers.Render.Values.build_value_ast/2` compiles that IR into quoted render-time expressions; `Render.Markers` and `Render` collect/substitute markers for loop/runtime paths. `convert_value_node/2` currently rejects any non-literal/non-compute AST call node as "unsupported expression", which blocks ref-bearing expressions such as `@plan == "starter"` in prop values (conditions already accept a fixed operator allowlist via `convert_condition_expr/3`).

## Goals / Non-Goals

**Goals:**
- Accept any Elixir expression that contains at least one `@ref`, in-scope loop variable, or `defui` argument in prop values, `if`/`unless` conditions, and `for` filters/options.
- Evaluate such expressions at render time with the same binding model as existing refs/`compute/1` (assigns for `@ref`, loop binding for loop vars, defui arg binding for defui args).
- Preserve the existing compile error and guidance for unsupported ref-free expressions.
- Keep implementation small and consistent with existing IR/transformer architecture.

**Non-Goals:**
- Sandboxing or restricting which functions ref-bearing expressions may call (same trust model as `compute/1`).
- Evaluating ref-free constant expressions at compile time.
- Changing `compute/1` behavior or removing it (it remains the explicit escape hatch, including for ref-free logic).
- New DSL syntax beyond allowing expressions where refs already exist.

## Decisions

### 1. Detect "ref-bearing" expressions and convert them, reject ref-free ones
- **Decision:** Add AST detection for ref-bearing expressions (contains `@name` ref node, a var in `ctx.loop_vars`, or `__dala_arg__`). `convert_value_node/2` will accept a generic AST node only when it is ref-bearing; otherwise it keeps the current `CompileError` with guidance.
- **Rationale:** Preserves the helpful typo/usage error for unsupported forms while enabling the requested expressions. Avoids silently accepting arbitrary non-ref expressions.
- **Alternative considered:** Accept all expressions. Rejected because it weakens guidance and changes behavior for accidental/broken expressions.

### 2. Represent ref-bearing expressions as converted AST nodes (marker-preserving)
- **Decision:** When converting a ref-bearing expression, recursively convert its children with the existing converters so refs become `{:dala_ref,...}` / `{:loop_ref,...}` / `{:defui_arg,...}` markers and nested supported constructs (`map_ir`, tuples, lists, compute) remain normalized. Return the reconstructed AST node (e.g. `{:==, meta, [dala_ref_marker, literal]}`) rather than inventing a new opaque marker.
- **Rationale:** Reuses the existing marker vocabulary and keeps the AST shape intact for any Elixir operator/call. Minimal parser change; no new IR type needed for most cases.
- **Alternative considered:** Synthesize a `fn assigns -> ... end` (compute-like). Rejected because it cannot represent loop-var/defui-arg bindings cleanly (those are not plain assigns lookups in all runtime paths) and would bypass existing marker substitution.

### 3. Teach render-time walkers to evaluate generic AST nodes
- **Decision:** Extend `Dala.Spark.Transformers.Render.Values.build_value_ast/2` to rebuild generic 3-tuple AST nodes by recursively building their args (placed after specific handlers). Extend `Render` ref-collection and `Render.Markers.substitute_markers/3` to traverse generic AST nodes so undeclared-ref warnings and runtime marker substitution keep working inside expressions.
- **Rationale:** A single generic walker covers operators and function calls without an allowlist. Specific handlers (`:op`, `:fn`, `:&`, `:map_ir`, markers) remain first.
- **Alternative considered:** Expand `@condition_binary_ops` / add per-operator IR. Rejected as incomplete for `<>`, arithmetic, and function calls.

### 4. Condition path reuses the same conversion
- **Decision:** Keep `convert_condition_expr/3` operator fast-path for known operators, but rely on the new ref-bearing `convert_value` fallback for operators/calls outside the allowlist. No separate condition-only evaluator.
- **Rationale:** Conditions and prop values share one resolution model; avoids divergent semantics.

## Risks / Trade-offs

- [Risk] Generic AST-node walker in `build_value_ast` could catch/mis-handle a tuple shape intended as data. → Mitigation: only apply to 3-tuples shaped like AST nodes (`is_list(meta) and is_list(args)`) and keep specific marker/IR handlers before the generic clause; add tests for maps/tuples/lists/compute/marker shapes.
- [Risk] Ref-bearing expressions can call arbitrary functions (same as `compute/1`). → Mitigation: document as same trust model as `compute/1`; no sandbox added.
- [Risk] Missing a walker (collect_refs/substitute_markers) would cause silent wrong warnings or unresolved markers in loop runtime paths. → Mitigation: add tests for undeclared-ref warning with expression, and for expressions inside `for` bodies using loop vars + `@ref`.
- [Risk] Ref-free expressions that previously errored could be accidentally accepted. → Mitigation: explicit ref-presence guard; regression test keeps ref-free expression error.

## Migration Plan

- No migration. Change is additive and backwards compatible.
- Rollback is a normal code revert; no data or wire format changes.

## Open Questions

- (none)

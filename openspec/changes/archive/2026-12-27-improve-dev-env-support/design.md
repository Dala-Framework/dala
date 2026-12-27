# Design

## Context

Dala already exposes runtime debugging primitives (`Dala.Test`, `Dala.Event.Trace`), platform logging (`Dala.Platform.NativeLogger`), and a dev-only UI preview/designer (`Dala.Designer` under `dev_tools/`). These pieces work, but are split across modules and missing common dev-loop affordances (remote log history, wait-for-condition inspection, and a clearer designer workflow). See `proposal.md` for motivation and the delta specs in `openspec/changes/improve-dev-env-support/specs/` for requirements.

Constraints:
- This repo is the Dala runtime library; changes must fit the existing on-device/host model and keep `mix format && mix credo --strict` clean.
- Runtime inspection/logging must work over Erlang distribution (`:rpc`/IEx) and must not require screenshots.
- Dev-only designer code stays in `dev_tools/` and must not leak into Hex package/runtime deps.
- No breaking API removals; existing entry points remain usable.

## Goals / Non-Goals

**Goals:**
- Provide additive, discoverable APIs for runtime inspection, event observation, and log access that agents can call remotely.
- Make logging diagnosable during dev sessions (level control + bounded recent history) without adding external services.
- Make UI preview/designer behavior predictable for supported Dala UI trees and code generation.
- Keep overhead near-zero when tracing/log-buffer features are disabled.

**Non-Goals:**
- New cross-repo CLI/deploy workflow changes in `dala_dev` or `dala_new` (follow-up if user-facing workflow changes).
- Full production observability platform (metrics backend, remote log shipping, tracing persistence).
- Rewriting the render engine or native bridge protocols.
- Making `dev_tools` designer a required runtime dependency.

## Decisions

### 1. Extend existing public entry points, add small focused dev modules
- **Decision:** Keep `Dala.Test` as the primary remote inspection entrypoint and add additive helpers there (e.g. wait/poll helpers, convenience wrappers around event trace/log retrieval). Add focused runtime modules for new stateful behavior (log buffer/handler; trace snapshot helpers) rather than overloading unrelated modules.
- **Rationale:** AGENTS.md and guides already teach `Dala.Test`; discoverability matters for agent use. Stateful concerns (log ring buffer) need an explicit owner.
- **Alternatives:** New top-level `Dala.Dev` facade only. Rejected as the only entrypoint because it would split the established workflow; a facade may still be added later but is not required.

### 2. Runtime logs use an OTP logger handler with bounded in-memory buffer
- **Decision:** Implement a bounded ring buffer as an OTP `:logger` handler/module (ETS or process-owned buffer; final choice during implementation based on testability). Expose query/clear/level APIs through a small Dala runtime module and surface remote-friendly wrappers in `Dala.Test`.
- **Rationale:** OTP logger already captures Elixir/native-bridged logs seen by BEAM; handler-based capture works on host and device and is queryable over RPC. Bounded buffer prevents memory growth.
- **Alternatives:** (a) Read platform logs only (logcat/unified log) — rejected because not uniform across platforms and not accessible through Erlang RPC alone. (b) Persist logs to disk — rejected for complexity and unnecessary I/O in dev loop.

### 3. Log level control targets development logger configuration explicitly
- **Decision:** Provide explicit API for setting/querying dev log level (primary logger/handler level as appropriate) and document scope. Default behavior remains unchanged unless developer changes level.
- **Rationale:** Remote debugging needs quick signal/noise control without rebuilding.
- **Alternatives:** Environment/config only — rejected because it cannot be changed on a connected running node.

### 4. Event tracing remains opt-in and cheap when off
- **Decision:** Keep `Dala.Event.Trace` ETS table presence as the enable/disable signal. Add additive helpers for draining/formatting recent traced events for debugging sessions; any event-history buffer is opt-in and bounded.
- **Rationale:** Preserves existing "zero cost when no tracers" property on hot event paths.
- **Alternatives:** Always-on event history — rejected due to overhead and memory growth.

### 5. Designer improvements stay in `dev_tools` and reuse Dala component definitions
- **Decision:** Keep `Dala.Designer`/preview code in `dev_tools/`. Fix/extend preview and codegen by aligning with `Dala.Ui.Component` metadata and existing DSL/widget conventions; add clear errors for invalid preview sources.
- **Rationale:** Dev-only dependency boundary is already established in AGENTS.md/mix.exs packaging. Reusing component metadata reduces drift.
- **Alternatives:** Move designer into runtime lib — rejected because it would blur package boundaries and risk Hex/runtime bloat.

### 6. Verification is test-first for runtime APIs
- **Decision:** Add ExUnit coverage for new runtime inspection/logging behavior (buffer bounds, level filtering, wait timeout/success, trace helpers). For designer/dev_tools, add focused tests where existing test harness supports it; otherwise verify via deterministic generated HTML/source fixtures.
- **Rationale:** Repo conventions require TDD discipline and format/credo cleanliness.

## Risks / Trade-offs

- [Log buffer memory growth] → Fixed max entry count and compact stored entry shape; clear API.
- [Logger handler ordering/performance overhead] → Keep handler lightweight, optional install for buffer capture, no-op/cheap path when disabled.
- [Trace history changes event-path cost] → History is opt-in; default remains existing table-exists check.
- [Designer preview drifts from real native rendering] → Scope spec to supported components/props and document preview as design aid, not pixel-perfect native truth.
- [API surface sprawl] → Prefer additive helpers on existing entry points (`Dala.Test`) and small dedicated modules with clear docs.

## Migration Plan

1. Add runtime log buffer/handler and inspection/trace helpers with tests (no behavior change unless used).
2. Wire optional dev install/startup hooks where appropriate (additive).
3. Improve designer preview/codegen and tests/fixtures.
4. Update guides/AGENTS docs for the new dev workflow.
5. Rollback: revert additive modules/helpers; existing `Dala.Test`/`NativeLogger`/`Trace`/`Designer` behavior remains.

No data migration required.

## Open Questions

- Should log-buffer capture be enabled by default in dev builds, or only when explicitly started? (Default can be decided during implementation if it does not change the spec behavior.)
- Should a small `Dala.Dev` convenience facade be added in addition to `Dala.Test` wrappers for discoverability?

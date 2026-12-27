# Proposal

## Why

Dala already has the core pieces for on-device development (Erlang distribution + `Dala.Test` inspection, `Dala.Event.Trace`, `Dala.Platform.NativeLogger`, and `Dala.Designer`), but they are fragmented and optimized for ad-hoc use. Agents and developers still lack a cohesive dev-environment surface for seeing what the app did (logs/events/renders), inspecting why, and iterating on UI without leaving the Dala workflow.

## What Changes

- Add a cohesive development-inspection capability for running Dala apps: richer remote inspection helpers around screen state, navigation, renders, and event flow so agents can observe and drive apps without screenshot-first debugging.
- Add a development-logging capability for runtime diagnostics: controllable log levels, an in-memory runtime log buffer that can be queried remotely, and a consistent developer-facing API for capturing early/native/Elixir logs during on-device runs.
- Add a UI design/preview capability that improves the existing designer workflow: more reliable preview rendering from Dala screen definitions/component trees, clearer generated-code output, and a smoother local design loop for Dala UI screens.
- Document the dev-environment workflow and assumptions so the runtime, dev tools, and agent guidance stay aligned.
- No **BREAKING** API removals planned; existing `Dala.Test`, `Dala.Event.Trace`, `Dala.Platform.NativeLogger`, and `Dala.Designer` entry points remain valid, with additive behavior and wrappers where needed.

## Capabilities

### New Capabilities
- `dev-runtime-inspection`: Remote runtime inspection and debugging for Dala screens, including state/render/event visibility and agent-friendly helpers for observing UI behavior on connected nodes.
- `dev-runtime-logging`: Runtime developer logging controls and access, including level management and queryable log history for host and on-device Dala runs.
- `dev-ui-designer`: Local UI preview/design workflow for Dala screens and component trees, including reliable preview rendering and code-generation support for iterating on screen design.

### Modified Capabilities
<!-- None. No existing openspec/specs entries. -->

## Impact

- Affected code: `lib/dala/test.ex`, `lib/dala/event/trace.ex`, `lib/dala/event/event.ex`, `lib/dala/screen/*`, `lib/dala/platform/native_logger.ex`, `lib/dala/platform/native.ex`, `lib/dala/app/*` (dev hooks/registration as needed), `dev_tools/dala/preview*.ex`, `dev_tools/mix/tasks/*`, and related tests.
- APIs: additive public dev APIs/modules under Dala runtime/dev_tools namespaces; no breaking changes to existing public functions.
- Dependencies/systems: may touch Erlang `:logger` handler configuration, Dala event dispatch path, and dev-tool rendering/codegen paths; no new external service dependency expected.
- Cross-repo note (assumption): this change plans runtime/dev_tools work in `dala` only. Follow-up `dala_dev` task/CLI and `dala_new` template alignment may be needed when user-facing workflows change, but are out of scope unless requested.

# Tasks

## 1. Runtime inspection APIs

- [x] 1.1 Add additive screen-inspection helpers in `Dala.Test` (snapshot fields and UI-tree lookup by text/id) and add ExUnit tests verifying snapshot contents and found/not-found lookup behavior.
- [x] 1.2 Add a bounded-time wait/poll helper for runtime conditions in `Dala.Test` and add ExUnit tests covering success-before-timeout and timeout-with-last-observed-value results.
- [x] 1.3 Add opt-in event trace capture/drain helpers around `Dala.Event.Trace` for debugging sessions (without changing default no-trace dispatch path) and add ExUnit tests verifying traced event visibility when enabled and no subscriber-buffer allocation when disabled.

## 2. Runtime logging buffer and controls

- [x] 2.1 Implement a bounded in-memory runtime log buffer/logger handler module with timestamp/level/message/source context entries and add ExUnit tests for chronological retrieval and max-size eviction.
- [x] 2.2 Add runtime log level set/get APIs and wire filtering behavior for development logging, with ExUnit tests verifying level query and that lower-level entries are filtered after level change.
- [x] 2.3 Add remote-friendly log retrieval/clear wrappers (e.g. via `Dala.Test` or a small runtime dev module) and add tests verifying logs can be queried through the runtime interface on a running node/process context.

## 3. UI designer and preview workflow

- [x] 3.1 Improve `Dala.Designer` static preview handling for supported Dala UI trees (valid module/map rendering and clear invalid-source errors) and add tests/fixtures verifying rendered HTML includes expected component/text/prop output.
- [x] 3.2 Improve Dala screen source generation from UI trees (including event handler stubs) and add tests verifying generated source preserves hierarchy/props and handler stubs.
- [x] 3.3 Verify local interactive designer start/export flow in `dev_tools` (manual or automated where harness exists) and document the supported workflow/limitations in module docs.

## 4. Documentation and validation

- [x] 4.1 Update relevant guides/AGENTS/dev-tools docs to describe the new dev inspection, logging, and designer workflows and verify documented commands/API examples match implemented names.
- [x] 4.2 Run `mix format` and `mix credo --strict` (and targeted tests for touched modules) and verify they pass for the change.

## Workflow follow-up

- When the user asks to implement this change, start the OpenSpec apply workflow in a new request.
- Archive the change after implementation/review requirements are satisfied and verify the archived result.

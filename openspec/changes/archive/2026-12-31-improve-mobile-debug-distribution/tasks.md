# Tasks

## 1. Dist config contract and status API

- [x] 1.1 Add a pure config-resolution path in `Dala.Connectivity.Dist` (node, suffix, cookie source, dist port default `9100`, delay/epmd timeout options, release gating) and verify unit tests cover precedence, suffix normalization, default port `9100`, and release-mode disablement.
- [x] 1.2 Add `Dala.Connectivity.Dist.status/0` (delegated by `Dala.Dist`) with structured states (`disabled`, `starting`, `waiting_for_epmd`, `started`, `skipped`, `failed`) plus resolved node/port/reason, and verify unit tests cover state transitions and backward-compatible `ensure_started/1` return behavior.
- [x] 1.3 Update Dist module docs/API docs for the new contract (env/opts/status semantics) and verify `mix docs`/doctest or targeted doc examples compile as applicable.

## 2. Android deferred startup reliability

- [x] 2.1 Refactor Android deferred startup to emit status transitions, use configurable EPMD wait (timeout/poll), keep `:kernel.start_epmd=false` and dist port min/max setup, and verify unit tests cover reachable-EPMD, timeout-skip, and Node.start failure classification.
- [x] 2.2 Ensure Android startup logs/status include resolved node name and port and that EPMD timeout/no-tunnel cases leave the app running with an actionable reason, verified by unit tests and a device/emulator run with tunnel absent.
- [x] 2.3 Document the adb-reverse/Mac-EPMD contract and troubleshooting (`mix dala.connect`, port 4369 tunnel, fixed dist port forwarding) in the relevant guide/docs and verify instructions match the implemented defaults/options.

## 3. iOS boot alignment

- [x] 3.1 Update iOS native boot (`ios/rust/src/dala_beam_ios.rs`) to use the shared dist config contract (default port `9100`, same env/option names, no hardcoded `dala_secret` cookie, release gating preserved) and verify the boot-arg construction logic/build configuration reflects the new defaults.
- [x] 3.2 Align iOS node naming/suffix behavior with the shared contract where supported by boot-time config, and verify with an iOS simulator/device boot that the reported node name and port match the configured values.
- [x] 3.3 Update iOS/device boot documentation for cookie/port/suffix/release behavior and verify the documented env/flags match the implementation.

## 4. Cross-platform verification

- [x] 4.1 Run targeted Elixir tests for `Dala.Connectivity.Dist`/`Dala.Dist` and confirm all new contract cases pass.
- [x] 4.2 Verify an Android dev connect flow end-to-end (EPMD tunnel present => started status and `Node.connect` works; tunnel absent => skipped timeout status, app still runs) using `mix dala.connect`/device workflow.
- [x] 4.3 Verify an iOS dev/release flow (dev boot exposes expected node/port/cookie config; release build disables remote debug distribution) and confirm no regression to normal app startup.

## Workflow follow-up

- Archive the change after implementation and review requirements are satisfied.
- Verify the archived result and synced specs.

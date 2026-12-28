# Proposal

## Why

The native UI bridge is the stability-critical seam of every Dala app: SwiftUI/Compose render trees produced by Elixir and send user interactions back. Today that seam is inconsistent and fragile:

- Native events still use the legacy per-render `clear_taps` + integer handle table delivering `{:tap, tag}` / `{:change, tag, value}`, while `guides/event_model.md` promises a canonical `{:dala_event, %Address{}, event, payload}` contract with target resolution, `render_id` staleness, and rich event vocabulary.
- Gesture, scroll, IME-composition, selection, and component events documented in `guides/events.md` have no wire representation in protocol v4; patch frames do not re-register handlers for inserted/replaced nodes, and handle indices are reused after `clear_taps` (stale native callbacks can hit the wrong handler).
- Event senders are duplicated as no-op stubs in `native/dala_beam/src/header.rs` with the same exported symbols as the real implementations in `native/dala_nif/src/ffi.rs`, so which implementation wins depends on link order.
- iOS drops render updates inside a 16 ms throttle window instead of coalescing, so UI state can silently diverge from BEAM state; Android has no Compose renderer or event wiring in this repo and reports patch application as unsupported.

The result is intermittent stale UI, lost or misrouted taps, and event APIs that work on one platform or code path but not others. This change rebuilds the native↔Elixir UI bridge around one versioned contract and makes both native platforms implement it.

## What Changes

- **BREAKING** — Bump the UI binary protocol from v4 to v5. Extend the canonical schema (`priv/protocol/v4.json` → v5 source) with explicit event registrations and event property tags for the full documented interaction vocabulary, a render/registration epoch, and patch-frame event updates. Regenerate Elixir, Rust, Objective-C, and Java constants; old v4 payloads are rejected with an explicit version error and runtime/native must be rebuilt together.
- Replace legacy per-render tap handles with a stable, generation-scoped event registration API: one batch registration per render (full tree and patch frames carry handler additions/removals), monotonic non-reusable handle IDs, atomic replacement, and automatic invalidation on screen/component teardown.
- Deliver all native-originated UI events as canonical `{:dala_event, %Address{}, event, payload}` envelopes to screens and stateful components, with correct widget kind, id, instance, `render_id`, and event payloads. Keep legacy `{:tap, tag}` / `{:change, tag, value}` shapes available only through an Elixir compatibility shim that screens can opt into; never double-deliver.
- Implement the complete native event sender surface (`dala_send_*`, gesture/scroll/IME/selection/component events) in exactly one Rust crate (`dala_nif`), remove duplicate/stub definitions from `dala_beam`, and expose structured results/payloads.
- Make render updates lossless and ordered: coalesce pending native updates instead of dropping them, serialize full-tree/patch application with a render epoch so stale or out-of-order frames cannot corrupt the retained tree, and keep the retained tree transactional on both platforms.
- Complete native platform support for the bridge:
  - iOS: wire all protocol v5 event properties to SwiftUI/UIKit handlers, remove lossy root throttling, make patch application main-thread-safe without deadlocking callers, and clean up callbacks/observers on teardown.
  - Android: add the Compose renderer and event wiring in-repo, implement full-tree rendering for the UI catalog, implement v5 patch application in `DalaBinaryProtocol`/`DalaBridge` (no more "not supported" fallback), and route events through the same sender contract.
- Harden native component (`native_view` / plugin) events and callbacks: typed payload decoding without runtime atom creation, per-instance handle lifecycle, re-entrancy-safe dispatch, and cleanup on unmount.
- Add cross-language golden vectors, Elixir/Rust/native host harness tests, concurrency/lifecycle/staleness tests, and an on-device verification checklist covering both platforms.

## Capabilities

### New Capabilities
- `native-ui-bridge`: Defines the runtime contract between native UI code and Elixir: event registration lifecycle, canonical event delivery and staleness semantics, native component event routing, render update ordering/coalescing, FFI symbol ownership, and cross-platform stability guarantees.

### Modified Capabilities
- `ui-binary-protocol`: Protocol version bumps to v5 with event registrations/event tags, render epoch, patch-frame handler updates, and Android patch application.
- `nif-bridge`: Single authoritative implementation of native-to-BEAM FFI event callbacks, handle safety, structured payloads, and symbol hygiene.
- `ui-component-platform-support`: iOS and Android native interaction support is completed for all catalog components and documented event types, including the Android Compose renderer now living in this repo.

## Impact

- Affected code: `priv/protocol/*` and generated constants (`lib/dala/ui/renderer/protocol.ex`, `native/dala_nif/src/protocol_generated.rs`, `ios/DalaProtocol.h`/`DalaBinaryProtocol.m`, `android/src/main/java/com/example/dala/DalaBinaryProtocol.java`), `lib/dala/ui/renderer*.ex`, `lib/dala/screen/*.ex`, `lib/dala/event/*.ex`, `lib/dala/ui/native_view*`, `native/dala_nif/src/{ffi,common,callbacks,protocol,tree}.rs`, `native/dala_beam/src/header.rs`, `ios/DalaNode.m`, `ios/DalaRootView.swift`, `ios/DalaViewModel.swift`, new Android Compose renderer/event sources under `android/src/main/java/com/example/dala/`, tests, golden vectors, and guides.
- APIs: native wire format is **breaking** (v5); Elixir screen/component event handlers move to canonical `{:dala_event, ...}` by default with an opt-in legacy shim; internal `clear_taps`/`register_tap` NIFs are replaced by batched registration.
- Dependencies/systems: coordinated runtime + native rebuild required (`mix dala.deploy --native`); Android adds Compose UI dependencies to the library module; no new external services.
- Risks: breaking native sync and UI update races are the main hazards; mitigated by golden vectors across four languages, render-epoch ordering, transactional tree updates, and host + device verification tasks.

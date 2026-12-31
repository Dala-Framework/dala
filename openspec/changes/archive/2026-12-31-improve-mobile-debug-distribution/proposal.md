# Proposal

## Why

Remote debug connectivity on mobile is unreliable and inconsistent across platforms. iOS starts Erlang distribution during native BEAM boot with hardcoded node/cookie/port arguments, while Android defers distribution to `Dala.Connectivity.Dist.ensure_started/1` to avoid a boot-time hwui mutex race and to work with an adb-reverse EPMD tunnel. The two paths expose different defaults, configuration sources, and failure visibility, so `mix dala.connect`/remote debugging can silently fail or behave differently per platform.

## What Changes

- Define one cross-platform contract for mobile Erlang node distribution used for remote debug: node naming/suffix policy, cookie source policy, dist port defaults/overrides, release gating, and EPMD ownership.
- Keep platform-specific start mechanisms where required (iOS boot-time dist args; Android deferred `Node.start/2` after EPMD readiness) but align their observable behavior and configuration surface.
- Make Android deferred distribution startup reportable: explicit status/outcome (waiting for EPMD, started, skipped, failed), resolved node/port, and actionable failure reason instead of fire-and-forget logging only.
- Standardize EPMD handling for the Android adb-tunnel case (`start_epmd=false`, configurable readiness timeout/poll, clear timeout/error reporting) while preserving the no-local-epmd conflict rule.
- Align release-mode behavior so release builds disable remote distribution consistently across native boot and Elixir runtime entry points.
- Add tests/docs for the distribution contract (Elixir unit tests for Dist decisions/state transitions; native boot contract documented/verified by build/runtime checks).

## Capabilities

### New Capabilities
- `mobile-node-distribution`: Reliable, cross-platform Erlang node distribution contract for mobile remote debugging (boot/start mechanism, naming, cookie/port config, EPMD tunnel handling, release gating, and status/diagnostics).

### Modified Capabilities
- None. (`otp-runtime-distribution` covers OTP runtime asset download/publishing and is unrelated to Erlang node distribution connectivity.)

## Impact

- Affected code: `lib/dala/connectivity/dist.ex`, `lib/dala/dist.ex`, iOS native boot (`ios/rust/src/dala_beam_ios.rs`), Android native boot (`android/jni/rust/src/lib.rs`), app startup templates/docs that call `Dala.Dist.ensure_started/1`.
- Affected workflows: `mix dala.connect` / adb reverse EPMD tunnel, multi-device node naming, release builds (`DALA_RELEASE` / native release flags).
- APIs: `Dala.Connectivity.Dist` may gain status/option/result surface; existing `ensure_started/1` behavior must remain safe when distribution cannot start.
- Dependencies/systems: OTP `:kernel`/`:net_kernel` distribution, EPMD, Android adb reverse tunnel, iOS/Android embedded ERTS boot args.

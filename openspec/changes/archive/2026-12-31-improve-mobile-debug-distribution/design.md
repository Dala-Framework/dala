# Design

## Context

See `proposal.md` for motivation. Current behavior is split by platform:

- iOS (`ios/rust/src/dala_beam_ios.rs`): non-release boot passes `-name`, hardcoded `-setcookie dala_secret`, and `-kernel inet_dist_listen_min/max` to `erl_start`; device bundle may start `epmd_ios_main()`. Release mode omits dist args.
- Android (`lib/dala/connectivity/dist.ex`): `ensure_started/1` is a no-op on iOS and async on Android. It sleeps (`:delay`, default 3000ms), polls TCP `127.0.0.1:4369` for up to 10s (expecting `adb reverse` to Mac EPMD), sets `:kernel` `start_epmd=false` and dist port min/max, then calls `Node.start/2` + `Node.set_cookie/1`. Failures/timeout are logged only; the function returns `:ok` after spawning.
- Android native boot (`android/jni/rust/src/lib.rs`) does not pass dist args and symlinks OTP helper executables.

Constraints:
- Android cannot start dist at BEAM boot (hwui mutex race/SIGABRT window).
- Android dev flow must not start a local EPMD when adb-reverse tunnel owns port 4369.
- Release builds must not expose remote debug distribution.
- Existing apps call `Dala.Dist.ensure_started/1` from `on_start/0`; safe no-op/skip behavior is required.

## Goals / Non-Goals

**Goals:**
- One observable cross-platform contract for dev debug distribution config and outcomes.
- Reliable Android deferred startup with explicit status and actionable failure reasons.
- Consistent release gating and defaults across Elixir and native boot paths.
- Preserve current platform mechanisms where required by runtime constraints.

**Non-Goals:**
- Making iOS and Android use the same boot mechanism.
- Redesigning Dala app boot/supervision.
- Reworking `mix dala.connect` transport (adb reverse/ios tunnel tooling) beyond documented contract.
- Providing production remote-distribution security beyond existing dev/debug scope.

## Decisions

### 1. Keep mechanism split, unify contract
- **Decision:** iOS keeps boot-time distribution arguments; Android keeps deferred Elixir startup. Both must satisfy the same config/status/release contract.
- **Rationale:** Android boot-time dist has a known crash race; iOS already boots dist safely. Consistency should target behavior/config, not identical timing.
- **Alternative:** Move iOS to deferred Elixir startup too. Rejected for now: unnecessary risk/regression on a working path and different embedded-boot model.

### 2. Shared config surface and precedence
- **Decision:** Standardize config keys/options: base node name, node suffix, cookie, dist port, delay, EPMD timeout/poll. Precedence: explicit `ensure_started` opts > environment variables > platform default. Native iOS boot reads the same env/config names where boot-time config is required.
- **Rationale:** Eliminates iOS/Android default drift (`9101` vs `9100`, hardcoded cookie vs env).
- **Alternative:** Keep separate platform knobs. Rejected: preserves current inconsistency.

### 3. Node naming rule
- **Decision:** Effective node name is `"<base>[_<suffix>]@<host>"` when a suffix is present; no suffix leaves base name unchanged. Suffix is trimmed; empty suffix ignored. iOS boot host selection remains platform-specific, but suffix application follows the same rule.
- **Rationale:** Supports multi-device debugging and existing Android behavior while making iOS predictable.
- **Alternative:** Force all platforms to `<module>_ios/android@127.0.0.1`. Rejected: breaks existing naming and iOS host/IP selection.

### 4. Cookie policy
- **Decision:** No hardcoded production/dev-secret literal in source paths. Cookie comes from explicit opt or env; fallback may derive a non-secret dev cookie but must log a warning. iOS boot path must not embed `dala_secret`.
- **Rationale:** Aligns with existing Dist docs and removes cross-platform security inconsistency.
- **Alternative:** Keep hardcoded iOS cookie for convenience. Rejected: inconsistent and easy to leak/copy.

### 5. Observable status API
- **Decision:** Add `Dala.Connectivity.Dist.status/0` (and delegate from `Dala.Dist`) returning structured state: `disabled | starting | waiting_for_epmd | started | skipped | failed`, plus resolved node/port/reason. `ensure_started/1` remains safe and backward-compatible; it returns `:ok` for disabled/no-op paths and may return `{:ok, status}` (or equivalent) for Android async start without breaking existing `:ok` callers.
- **Rationale:** Fire-and-forget currently hides why remote debug is unavailable.
- **Alternative:** Only improve logs. Rejected: logs are not machine-observable and are easy to miss.

### 6. Android EPMD readiness and startup handling
- **Decision:** Keep TCP probe to port 4369 as readiness gate (matches adb-reverse tunnel contract), but make timeout/poll configurable and report timeout distinctly. Keep `:kernel.start_epmd=false` and fixed dist port min/max before `Node.start/2`. Capture and classify `Node.start/2` result (`{:ok,_}` / already started / error) into status.
- **Rationale:** Minimal change that addresses the known 4369 conflict and gives actionable diagnostics.
- **Alternative:** Perform full EPMD protocol registration check before start. Possible follow-up; TCP probe is enough to detect missing tunnel.

### 7. Release gating
- **Decision:** A release build disables distribution in both native boot and Elixir runtime. Native release flags set/propagate `DALA_RELEASE=1`; Elixir `release_mode?/0` remains the runtime guard. No dist args/cookies are configured in release.
- **Rationale:** Single rule prevents accidental remote debug surface in release.
- **Alternative:** Elixir-only guard. Rejected: iOS native boot currently controls dist args.

## Risks / Trade-offs

- [Default port change breaks existing scripts] → Pick one default, document it, and allow explicit override; update dev tooling/docs in coordinated repos.
- [iOS boot cannot access same runtime env as Elixir in all launch modes] → Define supported config inputs for native boot (env/compile-time config) and keep Elixir API as canonical for Android.
- [Status API changes caller expectations] → keep `ensure_started/1` backward-compatible (`:ok` accepted) and add additive `status/0`.
- [More startup state] → keep state in a small supervised/registered holder or persistent term/agent only if needed; avoid heavyweight dependencies.
- [Android race remains timing-sensitive] → preserve delay; expose it as config and report failures clearly.

## Migration Plan

1. Add Dist status/config normalization in Elixir with unit tests (name/suffix/port/cookie/release/timeout decisions).
2. Update Android deferred startup to emit status transitions and classified outcomes.
3. Align iOS native boot args to shared config names/defaults and remove hardcoded cookie.
4. Update docs/templates (`mix dala.connect` contract, env vars, expected status/logs).
5. Verify on iOS sim/device and Android emulator/device: successful connect, missing-tunnel timeout, release no-dist.

Rollback: keep `ensure_started/1` API stable; revert to previous defaults behind one release if device-specific regressions appear.

## Open Questions

- None. (Default dist port resolved: `9100`, matching current Elixir/Android default; iOS boot and dala_dev scripts must align.)

# Embedded BEAM launcher (host-verifiable notes)

This change hardened launcher planning in host-testable pure helpers.

## Android launcher (`native/dala_beam`)

- `native/dala_beam/src/launch_plan.rs` provides pure helpers for:
  - argv construction with exact argc (excludes null terminator) and NUL rejection (`build_argv`, `argv_ptrs`)
  - required path validation (`validate_required_paths`)
  - runtime/default flag selection (`choose_flags`)
  - safe symlink alias decisions (`symlink_action`: create when missing, no-op when already correct, error when alias path is a non-symlink or points elsewhere)

Host tests:

```bash
cd native/dala_beam && RUSTFLAGS="-D warnings" cargo test
```

## iOS launcher (`ios/rust`)

iOS launcher source: `ios/rust/src/dala_beam_ios.rs`. Full iOS launcher host-test extraction is pending (staticlib crate); iOS host verification currently covers ObjC/Swift/native UI and protocol harnesses:

```bash
bash ios/tests/run_swift_typecheck.sh
bash ios/tests/run_protocol_harness.sh
```

## Full host suite

```bash
bash scripts/run_host_verification.sh
```

## Startup phases / diagnostics (coordinator model)

Pure state machines added for host verification:
- iOS: `ios/rust/src/startup_state.rs` (`Idle -> Preparing -> Starting -> Started|Failed`, idempotent/concurrent begin decisions)
- Android: `native/dala_beam/src/startup_state.rs` (same phase model)

These model single-shot startup, idempotent repeat start, and phase/error reporting for diagnostics/UI.

Diagnostics currently emitted by launchers include Android logcat (`DalaBeam`) and iOS startup error files in the app data/log directories (see launcher source). Host tests verify phase transitions and argv/path/symlink/bridge-input validation.

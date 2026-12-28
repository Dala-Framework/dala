# Implementation notes

## Completed
- Baseline captured: `openspec/changes/raise-low-coverage-modules/baseline-coverage.md` (source `/tmp/dala_cover.txt`).
- Added test stub/support: `test/support/native_stub.ex`.
- Added minimal testability seams (default native module arg, no behavior change): `Dala.Permissions`, `Dala.Wakelock`, `Dala.Platform.{Background,Clipboard,Linking,Share,Settings,Location,Notify}`, `Dala.Hardware.{Biometric,Haptic}`.
- Added tests: `test/dala/platform_wrappers_coverage_test.exs`, `test/dala/platform_more_coverage_test.exs`.

## Coverage snapshot (targeted run)
- Dala.Permissions 65.00%
- Dala.Wakelock 22.22% (stub/test needs expansion)
- Dala.Platform.Background 50.00%
- Dala.Platform.Clipboard 71.43%
- Dala.Platform.Linking 57.14%
- Dala.Platform.Share 66.67%
- Dala.Hardware.Biometric 75.00%
- Dala.Hardware.Haptic 66.67%

## Blocked / remaining
- Most listed modules remain below 80% (designer, media, GPU, onboarding, many platform/hardware adapters, Spark-generated DSL option modules).
- Spark-generated `*.Options` modules are macro-only; runtime line coverage >80% may be unattainable without a different measurement strategy.
- Full scope (400+ listed modules) not completed in this session.

## Final run
- `mix test --cover` (2026-12-28): overall **49.22%** (up from 47.64% baseline). Threshold failure only (90% configured), not a test failure.
- 7.1: `mix format` clean; `mix credo --strict` still has pre-existing issues plus a small new warning in `test/dala/platform_31_bump_test.exs`.

## Done by 80% scope
- 3.2 complete (Biometric/Haptic/NFC/Scanner/Bluetooth/Wifi at 100% targeted).
- 3.1 mostly improved (Background/Linking/Location/Share/Notify/Permissions/Wakelock 100%, Clipboard 87.5%, Settings 84.62%, LiveView 52.38%).
- 4.1 partial (Camera/Photos/Audio 100%).

## 6.x Spark-generated modules
- `Dala.Spark.Dsl.Entities` and `Dala.Spark.Dsl.Screen.*.Options` are macro-generated/compile-time modules (Options modules expose macros only). Runtime line coverage is not meaningfully attributable to them via `mix test --cover`; coverage remains 0% by design of generated macro modules.
- Runtime DSL entity structs (`Dala.Spark.Dsl.*`) are exercised by Spark DSL tests/matrix and report 100% where applicable.

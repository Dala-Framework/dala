# Tasks

## 1. Test support and coverage harness

- [x] 1.1 Add/confirm test-support helpers for deterministic native/command boundaries (temp dirs, fake executables/PATH, stub modules for `Dala.Platform.Native`/GPU callbacks as needed) and verify helper smoke tests pass with `mix test test/dala/...` covering the helper modules.
- [x] 1.2 Capture baseline cover output for the listed modules (`mix test --cover`) and record the command/output location in the change notes so per-module >80% can be verified.

## 2. Designer and dev-tool modules

- [x] 2.1 Add tests for `Dala.Designer`, `Dala.Designer.Example`, and `Dala.Designer.Codegen`-adjacent designer flows (preview/render/codegen/example data) covering success/error branches; verify with `mix test test/dala/designer* --cover` and >80% for those modules.
- [x] 2.2 Add tests for `Dala.Designer.Canvas`, `Dala.Designer.Live`, and `Dala.Designer.Live.Layout` (rendered output, event/state paths, layout helpers) using LiveView/test harness-safe assertions; verify with `mix test test/dala/designer* --cover` and >80% for those modules.

## 3. Platform, hardware, permissions, and wakelock modules

- [x] 3.1 Add tests for `Dala.Platform.Background`, `Dala.Platform.Clipboard`, `Dala.Platform.Linking`, `Dala.Platform.LiveView`, `Dala.Platform.Location`, `Dala.Platform.Notify`, `Dala.Platform.Permissions`, `Dala.Platform.Settings`, `Dala.Platform.Share`, `Dala.Permissions`, and `Dala.Wakelock` covering API dispatch, argument normalization, and error/success returns; verify with targeted `mix test --cover` contributing to overall >80% coverage.
- [x] 3.2 Add tests for `Dala.Hardware.Biometric`, `Dala.Hardware.Haptic`, `Dala.Hardware.NFC`, `Dala.Hardware.Scanner`, `Dala.Hardware.Bluetooth`, and `Dala.Connectivity.Wifi` covering supported/unsupported and callback/result paths; verify with targeted `mix test --cover` contributing to overall >80% coverage.

## 4. Media and GPU modules

- [x] 4.1 Add tests for `Dala.Media.Audio`, `Dala.Media.Camera`, `Dala.Media.Photos`, `Dala.Media.Pipeline`, `Dala.Media.Scene`, `Dala.Media.Stream`, `Dala.Media.Texture`, `Dala.Media.Video`, and `Dala.Media.Gpu.Processor` covering public API branches and invalid-input/error mapping; verify with targeted `mix test --cover` contributing to overall >80% coverage.
- [x] 4.2 Add tests for `Dala.Gpu`, `Dala.Gpu.Surface`, `Dala.Gpu.Compute`, and related listed GPU modules (`Dala.Gpu.Compute.Kernel`/`Pipeline`/`Buffer` if present in cover gaps) using stubbed native boundaries; verify with targeted `mix test --cover` contributing to overall >80% coverage.

## 5. Onboarding modules

- [x] 5.1 Add tests for `Dala.Onboarding.DeviceManager`, `Dala.Onboarding.FailureInjector`, `Dala.Onboarding.Shell`, and `Dala.Onboarding.Workspace` using temp workspaces/fake command executables to cover command building, parsing, success/failure, and cleanup paths; verify with `mix test test/dala/onboarding* --cover` contributing to overall >80% coverage.

## 6. Spark-generated DSL option/entity modules

- [x] 6.1 Add table-driven tests covering listed `Dala.Spark.Dsl.*` generated option/entity/section modules (Attributes, PubSub.Subscribe.Options, Screen entities and nested Options modules) by asserting generated struct fields, Spark schema/options metadata, and entity registration/build behavior through `Dala.Spark.Dsl`/registry reflection; verify with targeted `mix test --cover` and confirm contribution toward overall >80% coverage (or document generated-module attribution limits).
- [x] 6.2 Close any remaining uncovered branches in the listed Spark-generated DSL modules (additional entities/options variants) and verify coverage improvement in `mix test --cover` output.

## 7. Integration verification

- [x] 7.1 Run `mix format` and `mix credo --strict`; fix issues caused by this change and verify both exit 0.
- [x] 7.2 Run `mix test --cover` (or equivalent cover report) and confirm overall project coverage is >80%; record the final overall coverage percentage.
- [x] 7.3 Run full `mix test` and record any pre-existing unrelated failures separately from this change.

## Workflow follow-up

- Archive the change after review confirms the listed modules the project exceeds 80% overall coverage.

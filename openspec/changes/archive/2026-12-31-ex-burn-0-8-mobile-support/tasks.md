# Tasks

## 1. Dependency Update

- [x] 1.1 Bump `ex_burn` in `mix.exs` from `~> 0.7` to `~> 0.8` (optional: true) and refresh `mix.lock` to 0.8.x; verify `mix.lock` contains `ex_burn 0.8.x` and `mix deps.get` succeeds.

## 2. Mobile Runtime Wrapper

- [x] 2.1 Add `Dala.ML.Burn.Mobile` (`lib/dala/ml/burn/mobile.ex`) delegating to `ExBurn.Mobile` for `platform/0`, `arch/0`, `mobile?/0`, `target_triple/0`, `capabilities/0`, `serving_options/0`, and `diagnostics/0`, with optional-dependency guards consistent with existing Burn wrappers; verify the module compiles and returns safe results/errors when ExBurn is unavailable.
- [x] 2.2 Add tests for the mobile wrapper (platform/arch/mobile/target/capabilities/serving_options/diagnostics behavior and unavailable-target/error handling as applicable); verify `mix test test/dala/ml/burn_mobile_test.exs` passes.

## 3. Mobile Serving Defaults

- [x] 3.1 Update `Dala.ML.Burn.Serving` docs/typespecs to document the `:mobile` option and explicit-option precedence (delegating to ExBurn 0.8.0 semantics) without changing default behavior; verify the wrapper accepts `mobile: true` and existing serving calls remain unchanged.
- [x] 3.2 Add/update serving wrapper tests to cover `mobile: true` pass-through/defaulting expectations and preserved non-mobile defaults; verify `mix test test/dala/ml/burn_wrappers_test.exs` passes.

## 4. Documentation

- [x] 4.1 Update `guides/ex_burn.md` for ExBurn 0.8.0 mobile runtime support (new `Dala.ML.Burn.Mobile` API, mobile diagnostics/target inspection, serving `:mobile` option, and the f32-storage/value-rounding quantization note); verify the guide references match the implemented API names.
- [x] 4.2 Update Dala ML status notes in `AGENTS.md` (and any other Dala-owned Burn status text touched by this change) to reflect ExBurn 0.8.0 mobile support; verify the notes do not claim reduced-precision NIF storage.

## 5. Integration Check

- [x] 5.1 Run `mix format` and `mix credo --strict` for touched files and run targeted Burn tests (`mix test test/dala/ml/burn_wrappers_test.exs test/dala/ml/burn_mobile_test.exs` and any updated Burn coverage tests); verify all pass.

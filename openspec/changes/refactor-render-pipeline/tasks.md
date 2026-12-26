# Tasks

## 1. Behavior-locking baseline

- [x] 1.1 Add/extend renderer characterization tests covering full render, fast render, patch render, and encode helpers (`encode_frame`, `encode_set_text`, `encode_register_string`, `encode_event`, `encode_patch_node`) for representative trees; verify `mix test` passes for the touched test files.
- [x] 1.2 Add/extend tests for theme/token/default resolution paths used by the renderer (colors, spacing, radius, text size, component defaults); verify the tests fail if a token/default mapping changes.

## 2. Renderer module consolidation

- [x] 2.1 Extract protocol constants/opcodes and binary encoding helpers into focused internal module(s) under `Dala.Ui.Renderer.*` while keeping `Dala.Ui.Renderer` public API intact; verify characterization tests from 1.1 still pass.
- [x] 2.2 Extract token/theme/default-resolution logic into a focused internal module and delegate from `Dala.Ui.Renderer`; verify characterization tests from 1.2 still pass.
- [x] 2.3 Simplify `Dala.Renderer` into a thin facade with non-duplicative moduledoc and confirm `Dala.Ui.Renderer` remains the implementation entry point; verify repo call sites compile (`mix compile --warnings-as-errors` or `mix test`).

## 3. Screen render contract cleanup

- [x] 3.1 Clarify/rename internal render helpers in `Dala.Screen.Screen` to make skip/full/patch decisions explicit without changing behavior; verify existing screen/render tests pass.
- [x] 3.2 Update in-code references/docs (Renderer moduledocs, Screen/List/Style/Theme/Widgets comments) to point to the canonical module; verify `rg "Dala.Ui.Renderer|Dala.Renderer" lib` shows only intentional references.

## 4. Verification

- [x] 4.1 Run `mix format` and `mix credo --strict` for touched modules and fix any regressions; verify both commands exit cleanly.
- [x] 4.2 Run the full test suite (`mix test`) and confirm no render-related regressions; verify exit code 0.

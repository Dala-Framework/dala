# Tasks

## 1. Inventory and index

- [x] 1.1 Create a guide audit checklist (in working notes or commit message draft) mapping every `guides/*.md` file to its topic owner, primary code/command references to verify, and overlap notes; verify completeness with `ls guides/*.md` and confirm the checklist covers all 37 guides.
- [x] 1.2 Refresh `guides/README.md` into a complete topic-grouped index covering every existing guide with one-line descriptions, removing dead links (`why_beam.md`, `rustler_in_mob.md`, `rustler_message_sending.md`) and adding missing guides; verify by checking every `guides/*.md` filename appears in README (or is intentionally explained) and that all README links resolve to existing files.
- [x] 1.3 Update `guides/CATALOG.md` to match the same guide set/grouping or clearly point to `README.md` as the canonical index; verify the CATALOG/README guide lists do not conflict.

## 2. Orientation and getting-started guides

- [x] 2.1 Refresh `getting_started.md`, `agentic_coding.md`, and `device_setup.md` for current CLI/workflow names, prerequisites, and platform notes; add/adjust practical command examples and "when to use / related guides" notes; verify referenced commands/tasks exist (`rg -n "defmodule Mix.Tasks.Dala" lib/mix/tasks` / project docs) and examples use current syntax.
- [x] 2.2 Refresh `troubleshooting.md` and `testing.md` for current APIs/workflows (`Dala.Test`, device/setup issues, common fixes) with concrete examples; verify referenced modules/functions exist in `lib/` and links to related guides resolve.

## 3. UI and DSL guides

- [x] 3.1 Refresh `spark_dsl.md`, `components.md`, and `ui_design.md` for current Spark DSL syntax (attributes/screen blocks, container prop style, @refs/control flow where applicable), component naming, and examples; verify examples align with current DSL/widgets modules (`lib/dala/spark`, `lib/dala/ui`).
- [x] 3.2 Refresh `theming.md`, `styling.md`, `navigation.md`, and `screen_lifecycle.md` with clarified wording and small practical examples (tokens/styles/navigation flows/lifecycle hooks); verify referenced module/function names exist and cross-links point to the right guide.

## 4. Architecture, render, and event guides

- [x] 4.1 Refresh `architecture.md`, `build_and_beam_loading.md`, and `screen_manager_pubsub.md` for current terminology and clear scope; add cross-links/examples where helpful; verify key module/runtime names mentioned match current code.
- [x] 4.2 Refresh `render_engine.md`, `binary_protocol.md`, and `ui_render_pipeline.md` to remove conflicting/duplicative explanations by defining each guide's role (spec vs flow vs deep dive), updating stale API names, and adding/keeping focused examples; verify protocol/module references (`Dala.Ui.Renderer`, `priv/protocol/v4.json`, NIF names) match the codebase.
- [x] 4.3 Refresh `events.md`, `event_model.md`, and `event_audit.md` with clear scope boundaries, consistent event terminology, and practical examples; verify event module/prop names referenced exist in `lib/dala/event` or relevant UI code.

## 5. Data, platform, and native guides

- [x] 5.1 Refresh `data.md`, `storage.md`, `device_capabilities.md`, and `security.md` for current APIs/constraints and practical examples; verify referenced modules/functions exist and platform caveats are clearly labeled.
- [x] 5.2 Refresh `plugin_architecture.md`, `message_bus.md`, `rustler_complete.md`, and `liveview.md` for current behavior/terminology with scoped examples and cross-links; verify referenced modules/commands/files exist and stale names are removed.

## 6. ML, media, GPU, and operations guides

- [x] 6.1 Refresh `ios_ml_support.md`, `emlx_ios_summary.md`, `ml_training.md`, and `ex_burn.md` for current ML setup/API names (including `Dala.ML.setup/0` where relevant), constraints, and examples; verify referenced modules exist in `lib/dala/ml` and guidance matches current support notes.
- [x] 6.2 Refresh `media_runtime.md`, `gpu_compute.md`, and `gpu_render_pipeline.md` with clear scope, current module names, and practical examples/cross-links; verify referenced modules/files exist (`lib/dala/media`, `lib/dala/gpu`, `native/dala_gpu` as applicable).
- [x] 6.3 Refresh `ios_physical_device.md` and `publishing.md` for current workflow/command references and clear prerequisites; verify referenced commands/scripts/docs exist (`guides/ios_physical_device.md` cross-links, `mix` tasks, `dala_dev` references).

## 7. Consistency pass

- [x] 7.1 Run a docs consistency pass across `guides/`: fix broken internal links, stale file references, inconsistent terminology/heading formatting, and missing code fence languages where obvious; verify with `rg -n "\]\(([^)]+)\)" guides/README.md guides/CATALOG.md` (spot-check links), `ls guides/*.md`, and a quick scan for stale names found during the audit.
- [x] 7.2 Confirm the full guide set is covered and record any intentionally deferred device-runtime checks (commands/examples that require hardware/simulator) in the task notes/PR description; verify by rechecking the audit checklist against `ls guides/*.md` and `git diff --name-only -- guides`.

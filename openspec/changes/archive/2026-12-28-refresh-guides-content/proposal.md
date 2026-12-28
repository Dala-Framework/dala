# Proposal

## Why

The `guides/` documentation has drifted from the current codebase after recent refactors (Spark DSL, render pipeline, plugin system, new UI components, Dala.Test/Designer/App APIs). The index and several guides are stale or inconsistent, making onboarding and day-to-day reference harder than it should be.

## What Changes

- Audit and refresh all guides in `guides/` for accuracy against current code and behavior (APIs, module names, examples, terminology, and workflows).
- Clarify wording across guides: tighten introductions, use consistent terms (e.g., Spark DSL, `Dala.App.screens/1`, `Dala.Test`, `Dala.Designer`), and remove ambiguous or outdated phrasing.
- Add practical examples where guides are abstract (small DSL/UI snippets, command examples, expected outcomes), prioritizing high-use guides (getting started, components, spark_dsl, testing, agentic_coding, navigation, theming/styling, render/binary protocol, device setup/troubleshooting).
- Reorganize guide structure for discoverability:
  - Fix `guides/README.md` to be a complete, accurate index (remove links to missing files; include currently unlisted guides; group by topic with short descriptions).
  - Add/normalize "When to use / Prerequisites / Related guides" sections where helpful.
  - Reconcile overlapping guides (e.g., render pipeline vs binary protocol vs ui_render_pipeline; event_model vs events; screen_manager_pubsub vs pubsub/navigation) with clear scope notes and cross-links instead of duplicated/conflicting content.
- Make small consistency edits (headings, code fence languages, command formatting, file/path references) without changing product behavior.

Out of scope: changing runtime/library behavior, adding new features, or rewriting guides into a different documentation system.

## Capabilities

### New Capabilities

<!-- None. This is a documentation-only refresh with no spec-level behavior changes. -->

### Modified Capabilities

<!-- None. No existing spec requirements change (docs/wording/structure/examples only). -->

## Impact

- Affected docs: all files under `guides/` (including `guides/README.md` and `guides/CATALOG.md`) and any guide cross-links.
- Affected code: none intended (documentation-only change).
- Related systems/APIs to verify against while editing: `Dala.Spark.Dsl` / `Dala.Ui.*` components, `Dala.App` navigation helpers, `Dala.Test` inspection/interaction API, `Dala.Designer` preview workflow, render/binary protocol docs, device/deploy workflow docs.
- Risk: documentation may accidentally diverge further if examples are not checked against current code; tasks should include spot-verification of commands/APIs referenced in updated examples.

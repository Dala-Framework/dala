# Design

## Context

`guides/` contains 37 markdown guides (about 13.5k lines) covering orientation, architecture, UI, platform APIs, native/ML/media, and operations. The index (`guides/README.md`) is stale: it links to missing files (`why_beam.md`, `rustler_in_mob.md`, `rustler_message_sending.md`) and omits many existing guides (e.g., `binary_protocol.md`, `storage.md`, `device_setup.md`, `gpu_compute.md`, `plugin_architecture.md`, `ui_render_pipeline.md`). Recent codebase changes (Spark DSL/container props and verification, render pipeline/binary protocol refactor, plugin/widget refactors, new UI components, `Dala.App.screens/1`, `Dala.Test`/`Dala.Designer` workflows) increase the risk that examples and terminology have drifted.

See `proposal.md` for motivation and scope.

## Goals / Non-Goals

**Goals:**
- Make every guide accurate enough to follow against the current codebase, with clear wording and practical examples.
- Make `guides/README.md` the trustworthy entry point for all guides.
- Reduce duplication/confusion between overlapping guides by defining each guide's scope and cross-linking.
- Keep edits reviewable by using consistent structure and terminology across files.

**Non-Goals:**
- No runtime/API behavior changes, no new product features.
- No migration to a new docs site/generator; keep Markdown guides in `guides/`.
- No exhaustive line-by-line rewrite where content is already correct; focus on clarity, correctness, and missing examples.
- No speculative documentation for unimplemented/planned features except clearly marked existing future/plan docs.

## Decisions

### 1. Use a guide audit matrix and fix in topic batches
- **Decision:** Build a simple checklist (guide -> purpose -> primary code/modules/commands to verify -> overlap owner -> action) and update guides in batches by topic.
- **Rationale:** "All guides" is broad; batching prevents inconsistent terminology and makes review manageable.
- **Alternatives considered:**
  - *Edit guides ad hoc in file order*: faster to start, but likely to miss cross-links and leave inconsistent terms.
  - *Only fix guides mentioned in README*: misses the 16 unlisted guides and does not satisfy "all of them".

### 2. Make `guides/README.md` the canonical index
- **Decision:** Reorganize README into topic sections that cover every `.md` file in `guides/` (except README itself, optionally listing CATALOG purpose). Each entry gets a one-line description. Remove dead links; if a referenced topic is covered elsewhere, point to the existing guide.
- **Rationale:** The index is the first navigation surface and currently misleads users/agents.
- **Alternatives considered:**
  - *Keep README minimal and rely on CATALOG*: CATALOG exists but README is the conventional entry point; both should agree.
  - *Auto-generate index*: no existing docs generator in this repo; manual index is small and explicit.

### 3. Define ownership for overlapping guides
- **Decision:** Keep overlapping guides but give each a clear role and cross-links:
  - `binary_protocol.md`: wire-format spec/source of truth (fields, opcodes, vectors).
  - `render_engine.md`: runtime render flow and responsibilities.
  - `ui_render_pipeline.md`: deep implementation walkthrough/debugging details.
  - `events.md` / `event_model.md` / `event_audit.md`: usage, conceptual model, and audit/status respectively (confirm during edit).
  - `screen_manager_pubsub.md` / navigation/pubsub-related docs: clarify scope and link.
- **Rationale:** Removing files can break existing links; explicit scope reduces duplication while preserving entry points.
- **Alternatives considered:**
  - *Merge into one guide per topic*: cleaner long-term, but higher risk of broken links and larger rewrite.
  - *Leave overlaps unchanged*: keeps current confusion.

### 4. Normalize guide structure lightly
- **Decision:** Use a lightweight common structure where it fits: purpose/when to use, prerequisites (when relevant), main content, runnable/practical examples, related guides. Do not force identical headings on reference-style docs where it would harm readability.
- **Rationale:** Improves scanability and ensures examples exist without making guides rigid.
- **Alternatives considered:**
  - *Strict template for every guide*: consistent but unnatural for some deep/reference docs.
  - *No structure guidance*: misses the "reorganize/clarify" goal.

### 5. Verify examples against current code/commands
- **Decision:** For changed examples/snippets, verify module names, function signatures, DSL shape, and CLI/task names against current source (`lib/`, `dev_tools/`, `mix.exs`, AGENTS). Prefer small examples that reflect real APIs (`Dala.App.screens/1`, `Dala.Test.*`, `Dala.Designer.*`, Spark DSL syntax) and note platform constraints where relevant.
- **Rationale:** The main reported problem is drift after code changes; unverified examples would repeat it.
- **Alternatives considered:**
  - *Only textual cleanup*: faster but does not address staleness.
  - *Execute every command/example*: not feasible for device-specific guides in this environment; use source/command-surface verification and keep device-only steps labeled.

## Risks / Trade-offs

- [Large scope across 37 guides] → Batch by topic, keep a checklist, and prioritize high-traffic guides first while still touching every guide.
- [Examples drift from actual APIs] → Verify names/signatures against source and prefer minimal examples tied to real modules/tasks.
- [Reorganization breaks mental model or links] → Preserve existing file paths, add cross-links/scope notes instead of deleting/renaming files.
- [Over-editing introduces style churn] → Limit changes to clarity, correctness, structure, and examples; avoid rewriting correct technical detail.
- [Some platform-specific steps cannot be runtime-verified here] → Mark environment-specific steps clearly and verify command names/options from code/docs.

## Migration Plan

1. Inventory guides and classify by topic/overlap.
2. Update `guides/README.md` (and align `guides/CATALOG.md` if needed) as the index.
3. Refresh guides in batches, verifying APIs/commands/examples as edits are made.
4. Run a final consistency pass (stale links/names, missing index entries, obvious formatting issues).
5. Rollback strategy: revert the doc-only changeset; no data/runtime migration.

## Open Questions

- Should `guides/CATALOG.md` remain a separate catalog or be folded into README-style navigation? (Can be decided during implementation; either choice does not change scope or spec-level behavior.)

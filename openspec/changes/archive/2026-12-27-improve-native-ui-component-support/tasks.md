# Tasks

## 1. Audit and finalize component scope

- [x] 1.1 Audit the component catalog against iOS/Android renderers and record a parity matrix (component -> registry/widget/DSL/renderer/iOS/Android/tests) in the change notes or design follow-up context; verify the matrix covers every component in `Dala.Ui.Component.components/0` and explicitly marks the five candidates (`dropdown_select`, `link`, `pager`, `rich_text`, `swipe_actions`) as add/defer with reasons.
- [x] 1.2 Finalize the must-have new component contracts (names, props/events, categories) for the selected candidates and document any deferred candidate/substitution; verify each selected component has a written prop/event contract and the deferred list (if any) includes a reason.

## 2. Add `dropdown_select` component (new, first priority)

- [x] 2.1 Add `dropdown_select` to the component registry/widgets/DSL surface with documented props/events (options, selected value, placeholder/label, change/select handlers, disabled state as applicable); verify `mix test` covers registry/widget/DSL contract expectations for the new component.
- Deferred (user-confirmed scope narrow, 2026-12-27): 2.2 Implement `dropdown_select` iOS/Android native rendering + platform smoke verification.
- [x] 2.3 Add/update component docs/examples for `dropdown_select`; verify the documented example compiles/renders through the normal widget/DSL path used by docs/tests.

## 3. Add `link` component

- [x] 3.1 Add `link` to the component registry/widgets/DSL surface with documented props/events (destination/text/label, tap/open behavior contract); verify `mix test` covers registry/widget/DSL contract expectations for the new component.
- Deferred (user-confirmed scope narrow, 2026-12-27): 3.2 Implement `link` iOS/Android native rendering + platform smoke verification.
- [x] 3.3 Add/update component docs/examples for `link`; verify the documented example compiles/renders through the normal widget/DSL path used by docs/tests.

## 4. Add `pager` component

- [x] 4.1 Add `pager` to the component registry/widgets/DSL surface with documented props/events (pages/children, selected index, page change indicator behavior as applicable); verify `mix test` covers registry/widget/DSL contract expectations for the new component.
- Deferred (user-confirmed scope narrow, 2026-12-27): 4.2 Implement `pager` iOS/Android native rendering + platform smoke verification.
- [x] 4.3 Add/update component docs/examples for `pager`; verify the documented example compiles/renders through the normal widget/DSL path used by docs/tests.

## 5. Add `rich_text` component

- [x] 5.1 Add `rich_text` to the component registry/widgets/DSL surface with a minimal cross-platform contract (styled spans and/or basic markdown subset) and documented limits; verify `mix test` covers registry/widget/DSL contract expectations for the new component.
- Deferred (user-confirmed scope narrow, 2026-12-27): 5.2 Implement `rich_text` iOS/Android native rendering + platform smoke verification.
- [x] 5.3 Add/update component docs/examples for `rich_text`; verify the documented example compiles/renders through the normal widget/DSL path used by docs/tests.

## 6. Add `swipe_actions` component

- [x] 6.1 Add `swipe_actions` to the component registry/widgets/DSL surface with documented action/dismiss props and events; verify `mix test` covers registry/widget/DSL contract expectations for the new component.
- Deferred (user-confirmed scope narrow, 2026-12-27): 6.2 Implement `swipe_actions` iOS/Android native rendering + platform smoke verification.
- [x] 6.3 Add/update component docs/examples for `swipe_actions`; verify the documented example compiles/renders through the normal widget/DSL path used by docs/tests.

## 7. Improve support for existing catalog components

- Deferred (user-confirmed scope narrow, 2026-12-27): 7.1 Existing-component parity/support gap fixes beyond Elixir-surface audit notes.
- Deferred (user-confirmed scope narrow, 2026-12-27): 7.2 iOS/Android native support for audited existing-component gaps.
- Deferred (user-confirmed scope narrow, 2026-12-27): 7.3 Docs/examples for materially changed existing native components.

## 8. Integration verification

- [x] 8.1 Run focused verification for touched Elixir surfaces (`mix format`, `mix compile --warnings-as-errors` or project-equivalent compile check, and targeted `mix test` files for component/DSL/renderer changes); verify all commands pass.
- Deferred (user-confirmed scope narrow, 2026-12-27): 8.2 iOS/Android platform smoke/build verification.

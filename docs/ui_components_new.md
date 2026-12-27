# New UI Components: dropdown_select, link, pager, rich_text, swipe_actions

This document summarizes the five components added for native UI parity work.

## Components

### `dropdown_select`
- Props: `options` (`[%{label, value}]` or maps with string keys), `value`/`selected_value`, `label`/`placeholder`, `disabled`, `on_change`
- Event: `on_change` receives the selected option value as a string
- iOS: SwiftUI `Picker(.menu)`; updates via BEAM re-render
- Android: Compose button + inline option list; sends change via `nativeSendChangeStr`

### `link`
- Props: `text`, `url`, `on_tap`, `underline` (default true), `disabled`
- Event: `on_tap` takes precedence over `url`
- iOS: SwiftUI `Button` opening URL when no tap handler
- Android: Compose `Text` with click handler / ACTION_VIEW intent

### `pager`
- Props: `index`/`selected_page`, `show_indicator` (default true), `on_change`, children
- Event: `on_change` receives numeric page index
- iOS: SwiftUI `TabView` page style
- Android: Compose container with page indicator dots and left/right tap zones (no drag swipe gesture yet)

### `rich_text`
- Props: `text`, `spans` (list of `%{text, bold, italic, underline, size}`), `text_color`, `text_size`, `text_align`
- No primary interaction event
- iOS: concatenated SwiftUI `Text` spans (bold/italic/underline/size)
- Android: `AnnotatedString` spans (bold/italic/underline/size)

### `swipe_actions`
- Props: `leading_actions`, `trailing_actions` (`[%{id, label}]`), `on_action`, `on_dismiss`, `disabled`, children
- Event: `on_action` receives action id string
- iOS: action buttons rendered alongside content (SwiftUI `swipeActions` is List-row specific; visible buttons provide functional parity)
- Android: action buttons rendered inline before/after content (no drag-to-reveal gesture yet)

## Notes / Limitations
- Native renderers use the binary protocol (`set_root_binary`) as the primary path; encoder now includes the new props/events and iOS byte mapping was aligned to encoder kind indices.
- iOS/Android full simulator/emulator smoke is currently blocked by pre-existing build-pipeline migration breakage in templates/build scripts (missing Rust/C wiring and missing Android template files). Elixir-side compile/tests pass.
- Pager and swipe_actions use functional fallbacks on Android (tap zones/buttons) rather than full gesture parity.
- `on_dismiss` is encoded but not fully wired to a platform gesture in this pass.

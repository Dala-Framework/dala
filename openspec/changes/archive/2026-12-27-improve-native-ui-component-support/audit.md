# UI Component Audit (task 1.1 / 1.2)

## Scope

Audit of `Dala.Ui.Component.components/0` (53 components) across Elixir surfaces and native renderers.

Legend: ✅ present, ⚠️ partial/mismatch, ❌ missing, ❓ not confirmed in this repo.

## Candidate must-have missing components (from proposal)

| Candidate | Registry/Widget/DSL | iOS | Android | Decision |
|---|---|---|---|---|
| `dropdown_select` | ❌ | ❌ | ❓ (no renderer source in this repo) | **ADD**. Form select/picker is a must-have native pattern not covered by `menu`. |
| `link` | ❌ | ❌ | ❓ | **ADD**. Semantic link/open-URL action missing. |
| `pager` | ❌ | ❌ | ❓ | **ADD**. Paged swipe container with page index/indicator is distinct from `carousel`. |
| `rich_text` | ❌ | ❌ | ❓ | **ADD**. Multi-span/basic markdown-style text missing; contract will be minimal subset. |
| `swipe_actions` | ❌ | ❌ | ❓ | **ADD**. Swipe-to-reveal actions/dismissible row missing. |

No candidate deferred.

## Existing registry components vs iOS renderer (`ios/DalaRootView.swift`)

| Component | Registry | Widget module | iOS case | Notes / gap |
|---|---:|---:|---:|---|
| text | ✅ | Basic | ⚠️ (`label`) | Name/type mapping differs (`text` component rendered as `.label` case). Verify contract. |
| button | ✅ | Basic | ✅ `button` |  |
| icon | ✅ | Basic | ✅ `icon` |  |
| divider | ✅ | Basic | ✅ `divider` |  |
| empty_state | ✅ | Basic | ❌ | Declared but no iOS case found. |
| spacer | ✅ | Basic | ✅ `spacer` |  |
| text_field | ✅ | Inputs | ✅ `textField` |  |
| toggle | ✅ | Inputs | ✅ `toggle` |  |
| slider | ✅ | Inputs | ✅ `slider` |  |
| switch | ✅ | Inputs | ❌ (only `toggle`) | Declared separately; no explicit `switch` iOS case. |
| stepper | ✅ | Inputs | ❌ | Declared but no iOS case found. |
| image | ✅ | Content | ✅ `image` |  |
| avatar | ✅ | Content | ❌ | Declared but no iOS case found. |
| video | ✅ | Media | ✅ `video` |  |
| activity_indicator | ✅ | Content | ✅ `activityIndicator` |  |
| skeleton | ✅ | Content | ❌ | Declared but no iOS case found. |
| progress_bar | ✅ | Content | ✅ `progress` |  |
| status_bar | ✅ | Content | ✅ `statusBar` |  |
| refresh_control | ✅ | Containers/Extras | ✅ `refreshControl` |  |
| webview | ✅ | Media | ⚠️ `webView` | Case naming differs; verify parity. |
| camera_preview | ✅ | Media | ✅ `cameraPreview` |  |
| native_view | ✅ | NativeView | ✅ `nativeView` |  |
| tab_bar | ✅ | Nav | ✅ `tabBar` |  |
| list | ✅ | Layout/Containers | ⚠️ `lazyList` | Case name differs; verify props/events contract. |
| list_item | ✅ | Content/Layout | ❌ | Declared but no iOS case found. |
| checkbox | ✅ | Inputs | ✅ `checkbox` |  |
| radio | ✅ | Inputs | ✅ `radio` |  |
| chip | ✅ | Inputs | ✅ `chip` |  |
| snackbar | ✅ | Feedback/Extras | ✅ `snackbar` |  |
| fab | ✅ | Inputs | ✅ `fab` |  |
| icon_button | ✅ | Inputs | ✅ `iconButton` |  |
| segmented_button | ✅ | Inputs | ✅ `segmentedButton` |  |
| app_bar | ✅ | Nav | ✅ `appBar` |  |
| nav_bar | ✅ | Nav | ✅ `navBar` |  |
| nav_drawer | ✅ | Nav | ✅ `navDrawer` |  |
| nav_rail | ✅ | Nav | ✅ `navRail` |  |
| menu | ✅ | Nav | ✅ `menu` |  |
| date_picker | ✅ | Inputs | ✅ `datePicker` |  |
| time_picker | ✅ | Inputs | ✅ `timePicker` |  |
| search_bar | ✅ | Inputs | ✅ `searchBar` |  |
| carousel | ✅ | Extras | ✅ `carousel` |  |
| column | ✅ | Layout | ✅ `column` |  |
| row | ✅ | Layout | ✅ `row` |  |
| box | ✅ | Layout | ✅ `box` |  |
| scroll | ✅ | Containers | ✅ `scroll` |  |
| grid | ✅ | Containers | ❌ | Declared but no iOS case found. |
| modal | ✅ | Containers | ✅ `modal` |  |
| pressable | ✅ | Containers | ✅ `pressable` |  |
| safe_area | ✅ | Containers | ✅ `safeArea` |  |
| card | ✅ | Containers | ✅ `card` |  |
| badge | ✅ | Containers | ✅ `badge` |  |
| bottom_sheet | ✅ | Containers | ✅ `bottomSheet` |  |
| tooltip | ✅ | Containers | ✅ `tooltip` |  |

## Android renderer source

No Android UI renderer source was found in this repository (`android/` contains bridge/JNI only). Android renderer implementation may live in generated templates or another repo; this change will update Android code where source exists in-scope and record gaps explicitly.

## Selected contracts (task 1.2)

### dropdown_select (leaf)
- Props: `label`, `placeholder`, `options` (list of `%{label,value}`/maps), `value`, `on_change`, `disabled`, `text_color`, `background`, `accessibility_*`
- Events: `on_change` emits selected value.

### link (leaf)
- Props: `text`, `url`, `on_tap` (optional), `disabled`, `text_color`, `text_size`, `underline`, `accessibility_*`
- Events: `on_tap` when provided; otherwise native/link-open behavior by URL contract.

### pager (container)
- Props: `index`/`selected_page`, `on_change`, `show_indicator`, `accessibility_*`
- Children: pages.
- Events: `on_change` emits new page index.

### rich_text (leaf)
- Props: `text` (markdown-lite/string), `spans` (optional structured spans), `text_color`, `text_size`, `text_align`, `accessibility_*`
- Minimal contract: render plain text + basic emphasis/links subset; advanced markdown deferred if unsupported.

### swipe_actions (container)
- Props: `leading_actions`, `trailing_actions`, `on_action`, `on_dismiss`, `disabled`, `accessibility_*`
- Children: main content.
- Events: `on_action` with action id; `on_dismiss` when dismissed.

## Existing gaps to prioritize after new components
- `empty_state`, `skeleton`, `avatar`, `stepper`, `grid`, `list_item`, `switch` missing explicit iOS cases.
- `text`/`label`, `list`/`lazyList`, `webview` naming parity to confirm.

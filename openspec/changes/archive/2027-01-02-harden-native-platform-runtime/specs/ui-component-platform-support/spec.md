# Spec Delta

## ADDED Requirements

### Requirement: Renderer change detection reflects every encoded node change
Native renderers SHALL detect and apply changes to every rendered node property, event binding, node kind, and child identity/order, not only a legacy prop subset. SwiftUI node equality SHALL use one authoritative comparison covering all fields and children, node-kind switches SHALL compile exhaustively with a safe unknown-kind fallback, and type mismatches in property decoding MUST NOT discard valid values.

#### Scenario: Extended property change updates the UI
- **WHEN** a property outside the legacy layout subset changes, such as dropdown options, selected value, checked/toggle value, min/max/step, placeholder, title/label, source URL, or disabled state
- **THEN** the native renderer updates the affected view on the next render

#### Scenario: Child identity changes with same child count
- **WHEN** a node's children are replaced or reordered while retaining the same number of children
- **THEN** the renderer detects the changed child identities or order and updates the UI

#### Scenario: Event binding changes
- **WHEN** a node's event handler or registration identity changes
- **THEN** the renderer replaces the interaction binding so subsequent interactions target the new registration

#### Scenario: Unknown node kind is safe
- **WHEN** a renderer encounters a node kind it does not explicitly support
- **THEN** it renders a safe fallback without crashing and without breaking compilation due to a non-exhaustive switch

#### Scenario: Decimal picker value is accepted
- **WHEN** a date/time picker or another numeric-valued widget receives a decoded integer, float, or numeric string value
- **THEN** the value is interpreted without a failed cast and displayed as the corresponding picker value

### Requirement: Controlled widget state follows typed property updates
Both renderers SHALL synchronize controlled widget state (text fields, toggles/switches, sliders, checkboxes/radios, dropdowns, segmented controls, date/time pickers, and progress indicators) from typed `value` properties on every update, and user interactions SHALL report the widget's updated typed value. Programmatic updates SHALL be visible while avoiding disruption of active text input.

#### Scenario: Programmatic state update
- **WHEN** a render changes a toggle, slider, checkbox, dropdown, segmented control, date/time picker, or progress value
- **THEN** the visible control reflects the new typed value on the next render

#### Scenario: User change uses updated value
- **WHEN** a user changes a slider, toggle, dropdown, segmented control, or date/time picker
- **THEN** the emitted change/select event carries the new typed value matching the visible control

#### Scenario: Focused text field keeps user input
- **WHEN** a text field is focused while an unrelated render occurs
- **THEN** in-progress input is not reset, while a programmatic value change to an unfocused field updates its displayed text

### Requirement: Android Compose renders catalog components with real prop and style behavior
Every catalog component intended for Android SHALL render its primary content and apply its documented content, style, layout, and interaction props in Compose. A component MUST NOT be implemented as a no-op modifier, a generic slider/button substitute that changes its identity, or a single-item placeholder where the contract requires distinct behavior. Components without a viable platform implementation SHALL present an explicit documented unsupported fallback rather than appearing to work.

#### Scenario: Text and container styling
- **WHEN** a text node specifies color, underline, or font size, or a container specifies border color/width, background, padding, or alignment
- **THEN** Compose applies the corresponding color, underline decoration, font size, nonzero border width, background, padding, and alignment

#### Scenario: Date/time pickers and dropdowns render as their declared controls
- **WHEN** a date picker, time picker, or dropdown is rendered
- **THEN** it appears as a date/time/dropdown control, the dropdown exposes all supplied options and the selected option, and interaction emits the selected typed value

#### Scenario: Segmented buttons and tabs are selectable
- **WHEN** a segmented button, tab bar, app bar, or navigation component is rendered
- **THEN** its items are rendered as distinct selectable/labeled controls and selection emits the documented event rather than a generic tap on one label

#### Scenario: Media and embedded components
- **WHEN** an image, video, webview, camera preview, or native view node is rendered on Android
- **THEN** it displays its declared content or capability-backed view where supported, or an explicit documented fallback where the capability is unavailable

#### Scenario: Container components preserve children and layout
- **WHEN** containers such as scroll, grid, card, badge, tooltip, pressable, modal, or safe area are rendered
- **THEN** their children are rendered with the documented layout/scroll/overlay behavior and supported props applied

### Requirement: Stateful native interactions emit canonical typed events once
Both renderers SHALL emit canonical interaction events for supported components with the documented event kind and typed payload, SHALL emit exactly one event per user action, and MUST NOT emit interaction events for disabled components.

#### Scenario: Value-change interaction
- **WHEN** a user changes a slider, toggle, switch, checkbox, radio, text field, dropdown, segmented control, or date/time picker
- **THEN** exactly one change/select event is delivered with the value matching the control state

#### Scenario: Disabled interaction
- **WHEN** a component is marked disabled and the user attempts its interaction
- **THEN** no interaction event is emitted for that component

#### Scenario: Dismiss, submit, and gesture interactions
- **WHEN** a modal/bottom sheet is dismissed, a text field is submitted, or a gesture/scroll/composition event occurs
- **THEN** the documented canonical event is emitted once with the documented payload fields

#### Scenario: Interaction parity across platforms
- **WHEN** the same widget and interaction are exercised on iOS and Android
- **THEN** both platforms emit the same event kind and equivalent typed payload semantics

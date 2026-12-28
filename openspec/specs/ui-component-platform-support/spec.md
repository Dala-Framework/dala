# UI Component Platform Support Specification

## Purpose

Define the expected cross-platform rendering and interaction support for Dala UI catalog components so declared components behave consistently on iOS and Android.

## Requirements


### Requirement: Declared components have iOS and Android support
The system SHALL provide native rendering support on iOS (SwiftUI/UIKit) and Android (Compose) for every component declared in the UI catalog that is intended for cross-platform use, with the Android renderer source maintained in this repository.

#### Scenario: New catalog component renders on both platforms
- **WHEN** a newly added cross-platform catalog component is rendered on iOS and Android
- **THEN** each platform displays the component's primary content and applies its documented supported props

#### Scenario: Existing declared component is audited for platform support
- **WHEN** a declared catalog component is found to be missing or incomplete on one platform
- **THEN** the change records the gap and includes implementation tasks to bring the component to supported parity or explicitly marks it as platform-limited

#### Scenario: Android Compose renderer is present and built
- **WHEN** the Android library module is built
- **THEN** the in-repository Compose renderer compiles and renders catalog components from v5 full-tree payloads
### Requirement: Supported component interactions are delivered consistently
The system SHALL deliver documented interaction events for supported components as canonical event envelopes with consistent semantics across iOS and Android, including tap, value change, selection, submit, dismiss, gesture, scroll, and composition interactions where declared.

#### Scenario: User triggers a supported interaction
- **WHEN** a user performs a documented interaction on a supported component (such as tap, change, select, dismiss, or swipe action)
- **THEN** the runtime emits the corresponding canonical event payload expected by the component contract on both platforms

#### Scenario: Platform-specific interaction limitation is explicit
- **WHEN** a documented interaction cannot be supported with equivalent behavior on a platform
- **THEN** the component contract marks the limitation explicitly and the runtime exposes a predictable unsupported behavior instead of a silent failure
### Requirement: Component support changes are verified
The system SHALL include automated verification for new and materially improved component support, including cross-language protocol vectors, native host harnesses, and interaction event tests on both platforms.

#### Scenario: New component behavior is added
- **WHEN** a new component or a material support improvement is introduced
- **THEN** automated tests cover the component contract and platform-relevant rendering/behavior paths affected by the change

#### Scenario: Native interaction change is verified on both platforms
- **WHEN** an interaction prop or handler mapping is added or changed
- **THEN** tests or harness coverage verify the canonical event and payload on both iOS and Android before the change is considered complete
### Requirement: Android Compose renderer and event wiring live in this repository
The Android native layer SHALL render v5 full trees with Compose, apply v5 patch frames to its retained tree and UI, keep event registrations synchronized, and wire component interactions to the single native-to-BEAM event sender contract.

#### Scenario: Android renders a full tree
- **WHEN** a v5 full-tree payload containing catalog components is delivered to Android
- **THEN** the Compose renderer displays the corresponding UI and stores the retained tree and registrations

#### Scenario: Android applies a patch frame
- **WHEN** a v5 patch frame updates text, style, properties, or structure on Android
- **THEN** the visible Compose UI updates and the retained tree matches the patched state

#### Scenario: Android user interaction reaches Elixir
- **WHEN** a user taps, types, toggles, selects, scrolls, or performs a gesture on an Android-rendered component
- **THEN** the matching canonical event is delivered to the registered Elixir target
### Requirement: Component event property support is complete and explicit
Every event property accepted by a component contract SHALL have native wiring on iOS and Android or be explicitly documented as platform-limited; no supported event property may be accepted by the runtime and then silently dropped by the encoder, decoder, or native renderer.

#### Scenario: Event property has native wiring
- **WHEN** a widget is constructed with a documented event property such as tap, change, focus, submit, selection, gesture, scroll, or composition
- **THEN** the property is encoded in protocol v5, decoded by both native platforms, and delivered as the documented canonical event

#### Scenario: Unsupported event property is explicit
- **WHEN** an event property cannot be supported on a platform
- **THEN** the component contract marks it platform-limited and the runtime exposes a predictable unsupported result instead of silently dropping the handler

# UI Component Catalog Specification

## Purpose

Define the cross-platform UI component catalog that Dala exposes through its registry, widgets, and Spark DSL so common native mobile UI patterns are available without platform-specific escape hatches.

## Requirements

### Requirement: Catalog includes required missing native components
The system SHALL include catalog entries for must-have native UI components identified by the component audit, including components that cover form selection, semantic links, paged content, rich text, and swipe row actions.

#### Scenario: Missing must-have component is added to the catalog
- **WHEN** the audit identifies a must-have native UI pattern that has no Dala component equivalent
- **THEN** the change adds a catalog component with a documented name, type, category, and supported props/events for that pattern

#### Scenario: Candidate must-have components are evaluated
- **WHEN** the catalog is planned for this change
- **THEN** the candidate components `dropdown_select`, `link`, `pager`, `rich_text`, and `swipe_actions` are each included or explicitly deferred with a recorded reason in design/tasks

### Requirement: New catalog components are exposed through public authoring APIs
The system SHALL expose every added catalog component through the component registry, widget API, and Spark DSL authoring surface.

#### Scenario: Widget and DSL can construct a new component
- **WHEN** a developer uses the widget API or Spark DSL to declare a newly added catalog component
- **THEN** the component resolves to the declared component type with its supported props/events accepted by validation

#### Scenario: Registry metadata is complete for a new component
- **WHEN** a new component is added to the catalog
- **THEN** the registry entry includes its category, prop schema/defaults, and documentation needed by downstream DSL/renderer/devtools consumers

### Requirement: Catalog changes preserve existing component identity
The system SHALL preserve existing component names and type identities when adding or improving catalog support.

#### Scenario: Existing component remains available after catalog expansion
- **WHEN** new components or props are added to the catalog
- **THEN** existing component names and type atoms continue to resolve without requiring caller renames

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

### Requirement: Registry metadata is complete for every component
Every component in the catalog SHALL declare its category, canonical prop list, defaults, documentation, and positional content used by authoring APIs; container components MUST declare their children key and leaf components MUST NOT accept children.

#### Scenario: Container metadata is correct for list_item
- **WHEN** the catalog is inspected for `list_item`
- **THEN** `list_item` is categorized as a container, declares its children key, and accepts child nodes

#### Scenario: Positional content metadata exists
- **WHEN** a component supports a positional first argument such as `native_view`'s module or `text`'s content
- **THEN** the registry declares which prop receives that positional argument instead of authoring APIs guessing from prop order

#### Scenario: Metadata completeness is swept automatically
- **WHEN** the catalog consistency tests run
- **THEN** every registered component is checked for category, non-empty prop declarations, defaults map, documentation, and positional metadata where applicable

### Requirement: Every catalog component has a matching widget constructor
Every registered component SHALL have a `Dala.Ui.Widgets` constructor with the same name that accepts the component's declared props and produces a node of the declared type and category, accepting children for containers.

#### Scenario: list_item has a widget constructor
- **WHEN** a developer calls `Dala.Ui.Widgets.list_item` with props and children
- **THEN** it returns a `:list_item` node containing the supplied children

#### Scenario: Every registered component has a constructor
- **WHEN** the widget/catalog consistency test iterates all registered components
- **THEN** each component name resolves to an exported `Dala.Ui.Widgets` function

#### Scenario: Constructing with all declared props preserves them
- **WHEN** a test constructs each component with every prop declared in its registry entry
- **THEN** each declared prop is present in the produced node (unless intentionally transformed to its canonical equivalent)

### Requirement: Registry and authoring APIs agree on accepted props
The catalog's prop list SHALL be the canonical set accepted by both widget constructors and the DSL; writing any declared prop MUST NOT be dropped by normalization, and passing an undeclared prop MUST fail DSL validation.

#### Scenario: Declared prop survives widget and DSL construction
- **WHEN** a prop is declared for a component, such as an accessibility or layout prop
- **THEN** both the widget constructor and the DSL emit that prop in the rendered node

#### Scenario: Undeclared prop fails DSL validation
- **WHEN** a screen passes a prop not listed in the component's registry entry
- **THEN** DSL compilation fails with an error and a suggestion when a close prop exists

#### Scenario: Drift between registry and authoring props fails tests
- **WHEN** a component's registry prop list and its widget/DSL normalization diverge in either direction
- **THEN** the catalog consistency test fails and names the component and mismatched props

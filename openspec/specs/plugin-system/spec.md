# Plugin System Specification

## Purpose

Define how Dala plugins are authored, identified, registered, managed through lifecycle transitions, auto-registered, validated as manifests/protocols, and integrated with runtime UI components and events.

## Requirements

### Requirement: Consistent plugin authoring metadata
Both supported plugin declaration styles (top-level declarations and the `plugin do` block) SHALL normalize to the same plugin metadata shape, including canonical module identity, optional name alias, versions, components, props, events, capabilities, permissions, dependencies, platforms, and native modules. Duplicate component declarations MUST be rejected with a clear error.

#### Scenario: Equivalent DSL styles
- **WHEN** two plugins declare the same components, permissions, platforms, and native modules using the top-level style and the `plugin do` style
- **THEN** their normalized plugin metadata matches except for module identity and names

#### Scenario: Named plugin keeps module identity
- **WHEN** a plugin is declared with a custom `name:` option
- **THEN** its canonical module identity and name alias are both recorded and retrievable

#### Scenario: Duplicate component declaration
- **WHEN** a plugin declares the same component name twice
- **THEN** compilation or registration fails with an error naming the duplicate component

### Requirement: Canonical plugin registry identity and indexing
The plugin registry SHALL key plugins canonically by module/identity while supporting lookup by module, name alias, and component type. Component ownership, capability, and plugin indexes MUST be unique and deterministic, registration MUST reject conflicts with another plugin without partial changes, re-registration MUST update rather than duplicate entries, and unregistering a plugin MUST remove only entries it owns.

#### Scenario: Named plugin lifecycle lookup
- **WHEN** a plugin with a custom name alias is registered and looked up by module or alias
- **THEN** both lookups return the same plugin and lifecycle/status operations work through either identifier

#### Scenario: Component conflict is atomic
- **WHEN** a second plugin tries to register a component type already owned by another plugin
- **THEN** registration returns an error naming the conflict and the registry remains unchanged

#### Scenario: Re-register and unregister are clean
- **WHEN** a plugin is registered twice and then unregistered
- **THEN** its component/capability entries appear once and unregistering removes its components, status, and state without affecting other plugins

### Requirement: Explicit plugin lifecycle state machine
Lifecycle operations SHALL reject unregistered plugins with `{:error, :not_registered}` and invalid transitions with structured transition errors. Initialization, activation, deactivation, and cleanup SHALL follow their documented transitions, pass current state to `cleanup/1`, clear state on successful cleanup, and mark callback failures as `:error`.

#### Scenario: Lifecycle transition sequence
- **WHEN** a registered plugin is initialized, activated, deactivated, re-initialized, and cleaned up
- **THEN** each step returns its documented success result and status reflects each transition

#### Scenario: Unregistered and invalid operations
- **WHEN** lifecycle or capability operations are called for an unregistered plugin or in the wrong state
- **THEN** they return `{:error, :not_registered}` or `{:error, {:invalid_transition, from, to}}` and platform queries return `false` without raising

### Requirement: Dependency and bulk lifecycle behavior
Plugins SHALL declare dependencies by module or name, and activation SHALL fail with an unsatisfied-dependency error when a dependency is missing, unregistered, or version-incompatible. Dependency ordering, capability negotiation, platform queries, and bulk `init_all`/`cleanup_all` MUST be deterministic and report the failing plugin or cycle.

#### Scenario: Unsatisfied dependency blocks activation
- **WHEN** a plugin declares a dependency that is missing or version-incompatible
- **THEN** activation returns an unsatisfied-dependency error and the plugin remains initialized

#### Scenario: Bulk lifecycle failure reporting
- **WHEN** multiple plugins have dependencies or a cycle
- **THEN** dependency ordering is deterministic and a cycle or failing plugin is returned explicitly without silently skipping it

### Requirement: Plugin auto-registration at application startup
Application startup SHALL auto-register modules that implement the `Dala.Plugin` behaviour using the runtime's actual BEAM behaviour metadata, in deterministic order. Auto-registration MUST respect the `:auto_register_plugins` configuration (disabled when `false`, unrestricted when `true`, or restricted to an explicit module list), skip already registered plugins, and log/continue when one plugin module is malformed instead of aborting startup.

#### Scenario: Behaviour plugins are discovered
- **WHEN** an application starts with a loaded plugin module and auto-registration enabled
- **THEN** the plugin is registered and its components are discoverable

#### Scenario: Auto-registration disabled or restricted
- **WHEN** `:auto_register_plugins` is `false` or an explicit module list
- **THEN** no plugins or only the listed plugins are auto-registered

#### Scenario: Broken plugin does not abort startup
- **WHEN** one discovered module raises during plugin metadata generation or registration
- **THEN** startup continues, other valid plugins register, and the failure is logged

### Requirement: Manifest validation and safe registration
Plugin manifest generation SHALL include required schema, protocol, native API, component, capability, permission, dependency, platform, and event metadata. Decoding and registration from JSON/manifests MUST validate required fields, types, known platforms/capabilities, version compatibility, and component shapes; reject invalid manifests with `{:error, reason}` without changing the registry; register one plugin per manifest; and MUST NOT create new atoms from untrusted manifest strings.

#### Scenario: Valid manifest round-trip
- **WHEN** a plugin manifest is generated, encoded to JSON, decoded, and registered
- **THEN** registration succeeds and the registered plugin exposes the manifest's components and metadata

#### Scenario: Invalid manifest rejected
- **WHEN** a manifest is malformed JSON, missing required fields, uses an unsupported protocol/version, or contains an invalid platform/component shape
- **THEN** decoding/registration returns `{:error, reason}` and leaves the registry unchanged

#### Scenario: Manifest strings do not leak atoms
- **WHEN** a manifest contains unknown or adversarial names in permissions, dependencies, capabilities, or component identifiers
- **THEN** processing rejects or preserves them without creating new atoms

### Requirement: Plugin protocol version metadata
`use Dala.Plugin` SHALL default a plugin's protocol version to the runtime's current UI protocol version unless explicitly overridden, and generated protocol/manifest metadata SHALL report the version used and reject incompatible manifests at registration.

#### Scenario: Default protocol metadata
- **WHEN** a plugin is declared without an explicit protocol version
- **THEN** its normalized metadata and generated manifest report the runtime's current protocol version

#### Scenario: Explicit protocol override
- **WHEN** a plugin declares an explicit protocol version and generates its protocol spec
- **THEN** the spec reports that explicit version while compatibility checks reject mismatched manifests at registration

### Requirement: Safe plugin protocol codecs
Plugin protocol generation SHALL map component properties deterministically to field numbers/tags. Event/value decoding MUST bounds-check input before slicing and return structured `{:error, reason}` errors for malformed/truncated data, unknown type tags, or unknown event/field names, without creating atoms from untrusted wire strings. Valid encodings SHALL round-trip unchanged.

#### Scenario: Event and value round-trip
- **WHEN** a valid event or property value is encoded and decoded
- **THEN** the decoded event name, field names, and values match the original input

#### Scenario: Malformed wire data
- **WHEN** a truncated binary, unknown type tag, or unknown event/field name is decoded
- **THEN** decoding returns `{:error, reason}` without raising or growing the atom table

#### Scenario: Protocol version metadata
- **WHEN** protocol spec or manifest metadata is generated for a plugin
- **THEN** it reports the current runtime protocol version and generated compatibility checks reject mismatched manifests at registration

### Requirement: Plugin components participate in UI rendering and events
Registered plugin component types SHALL be renderable as native-view nodes in UI trees, requiring a valid `:id` prop and surfacing a clear error when it is missing. Component events SHALL be dispatched to the owning plugin's `handle_event/3` callback with the plugin's current runtime state, persist `{:ok, new_state}` in the registry, trigger the normal component-changed refresh path, and keep the component alive/log errors when a callback fails.

#### Scenario: Rendering a plugin component
- **WHEN** a screen renders a node whose type is a registered plugin component with an `:id`
- **THEN** native-view expansion creates the component entry with the plugin component identity and renders its props

#### Scenario: Plugin handles a component event
- **WHEN** a native component event arrives for a registered plugin component
- **THEN** the plugin's `handle_event/3` is called with the current registry state, a successful returned state is stored, and the owning screen receives the component-changed message

#### Scenario: Missing id or failing handler
- **WHEN** a plugin component node omits `:id` or its `handle_event/3` returns an error
- **THEN** missing `:id` raises a clear argument error, while handler failures are logged and the component remains alive with its previous state

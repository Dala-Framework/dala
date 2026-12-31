# Mobile Node Distribution Specification

## Purpose

Defines a reliable, cross-platform contract for Erlang node distribution used for remote debugging of Dala mobile apps.

## Requirements

### Requirement: Release builds disable remote debug distribution
The runtime SHALL NOT enable Erlang node distribution for remote debugging in release builds.

#### Scenario: Release app starts
- **WHEN** a release-built mobile app starts
- **THEN** Erlang node distribution for remote debugging is not started
- **AND** the app continues normal startup

### Requirement: Development builds use a consistent distribution configuration contract
The system SHALL apply one configuration contract for development debug distribution across iOS and Android, covering node identity, node suffix, distribution cookie, and distribution port.

#### Scenario: Same configuration is provided on both platforms
- **WHEN** a development build is started with the same node identity, suffix, cookie, and port configuration on iOS and Android
- **THEN** both platforms resolve the same effective node name and distribution port
- **AND** both platforms use the provided cookie for distribution authentication

#### Scenario: Device suffix is configured
- **WHEN** a development build provides a node suffix for a device
- **THEN** the effective node name includes that suffix
- **AND** the base node identity remains identifiable

### Requirement: Distribution startup reports observable status
The system SHALL expose observable distribution startup status for development builds, including the resolved node identity, port, and outcome.

#### Scenario: Distribution starts successfully
- **WHEN** development distribution startup completes successfully
- **THEN** status reports a started outcome
- **AND** status includes the resolved node name and distribution port

#### Scenario: Distribution cannot start
- **WHEN** development distribution startup cannot complete
- **THEN** status reports a skipped or failed outcome with an actionable reason
- **AND** the app remains running

### Requirement: Android deferred startup waits for external EPMD tunnel
On Android development builds, the runtime SHALL defer distribution startup until the configured startup delay elapses and an external EPMD endpoint is reachable, without starting a local EPMD daemon.

#### Scenario: External EPMD becomes reachable
- **WHEN** Android distribution startup waits for EPMD and the external EPMD endpoint becomes reachable before timeout
- **THEN** the runtime starts Erlang distribution without starting a local EPMD daemon
- **AND** status reports a started outcome

#### Scenario: External EPMD does not become reachable
- **WHEN** Android distribution startup waits for EPMD and the external EPMD endpoint is not reachable before timeout
- **THEN** the runtime does not start Erlang distribution
- **AND** status reports a skipped outcome that identifies EPMD readiness timeout
- **AND** the app remains running

### Requirement: iOS development startup follows the shared distribution contract
On iOS development builds, the runtime SHALL start distribution using the same node identity, cookie, port, and release-gating contract as other supported platforms.

#### Scenario: iOS development build starts
- **WHEN** an iOS development build starts with configured distribution settings
- **THEN** Erlang distribution is started with the resolved node name, configured cookie, and configured port
- **AND** status reports a started outcome

#### Scenario: iOS release build starts
- **WHEN** an iOS release build starts
- **THEN** no remote debug distribution node name or cookie is configured for startup

# Dev Runtime Logging Specification

## Purpose

Provide developer-facing runtime logging controls and access for Dala apps so logs produced during local and on-device development can be configured and inspected without an external log pipeline.

## Requirements

### Requirement: Runtime log level control
The system SHALL allow developers to set and query the runtime log level used for Dala development logging.

#### Scenario: Set log level
- **WHEN** a developer sets the development log level to a supported level
- **THEN** subsequent runtime logs below that level are filtered from developer log output and the configured level is reported as active

#### Scenario: Query log level
- **WHEN** a developer requests the current development log level
- **THEN** the system returns the active level

### Requirement: Queryable runtime log buffer
The system SHALL keep a bounded in-memory buffer of recent runtime log entries that developers can query during a running session.

#### Scenario: Retrieve recent logs
- **WHEN** the app has emitted runtime log entries and a developer requests recent logs
- **THEN** the system returns the buffered entries in chronological order with timestamp, level, and message

#### Scenario: Buffer limit enforced
- **WHEN** the number of runtime log entries exceeds the configured buffer limit
- **THEN** the system retains only the most recent entries up to that limit

### Requirement: Remote log access
The system SHALL allow developers connected to a running Dala node to retrieve recent runtime log entries through the runtime developer interface.

#### Scenario: Remote retrieval
- **WHEN** a developer connected to a running Dala node requests recent logs
- **THEN** the system returns buffered log entries from that node without requiring a separate external log collection service

### Requirement: Log source context
The system SHALL include source context for runtime log entries when that context is available.

#### Scenario: Log entry with source context
- **WHEN** a runtime log entry is recorded with module or screen context
- **THEN** the returned log entry includes that source context alongside timestamp, level, and message

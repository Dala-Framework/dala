# Background Execution Specification

## Purpose

Define a truthful, platform-sanctioned background execution contract for mobile apps: bounded iOS background tasks, explicit Android foreground services, structured lease and error reporting, and safe background-mode defaults in generated projects.

## Requirements

### Requirement: No audio-session keep-alive or invented background modes
Dala SHALL NOT use silent, inaudible, or otherwise fake audio sessions to keep an application alive, and MUST NOT add `audio` to an iOS app's `UIBackgroundModes` on behalf of an app that does not actually play audio. Background execution SHALL rely only on mechanisms sanctioned by the host platform.

#### Scenario: Requesting background work on iOS
- **WHEN** an application requests background execution without genuine audio playback
- **THEN** no silent audio session or audio-session category change occurs, and no `audio` background mode is added to the application's Info.plist

#### Scenario: Genuine background audio remains app-owned
- **WHEN** an application genuinely plays background audio
- **THEN** the application opts into `UIBackgroundModes` `audio` and configures real audio playback itself rather than requesting a silent keep-alive

### Requirement: Structured acquisition outcomes
Requesting background execution SHALL return a lease describing the granted mode (`:finite_task` or `:foreground_service`) on success, or a structured error identifying why no execution was granted (`:unsupported`, `:not_configured`, `:permission_denied`, `:unavailable`, or `:invalid_request`). The runtime MUST NOT report success when the platform mechanism was not started, and MUST NOT crash when the native implementation is unavailable.

#### Scenario: Platform accepts a request
- **WHEN** the platform accepts a background execution request
- **THEN** the call returns a success lease containing a unique identifier and the granted execution mode

#### Scenario: Platform rejects or cannot start a request
- **WHEN** the platform mechanism is unavailable, unsupported, not configured, or denied by permissions or a start restriction
- **THEN** the call returns the corresponding structured error and creates no lease or native background state

#### Scenario: Native implementation is unavailable
- **WHEN** the native NIF is not loaded or the host platform is not mobile
- **THEN** the call returns `{:error, :unsupported}` instead of `:ok` or an unhandled exception

### Requirement: Bounded iOS background tasks
On iOS, granted background work SHALL use the system finite background-task mechanism and remain bounded by the OS-allotted execution time. The runtime SHALL end the system task identifier on explicit release or expiration, notify the requester when the task expires, and MUST NOT provide or claim an indefinite iOS keep-alive path.

#### Scenario: App releases before expiration
- **WHEN** an application acquires a finite task and releases its lease before the OS deadline
- **THEN** the runtime ends the corresponding system background task and does not emit an expiration event for that released lease

#### Scenario: OS expires the task
- **WHEN** the OS expiration handler fires for an active lease
- **THEN** the runtime ends the system task identifier and delivers an expiration event containing the lease identifier to the process that acquired it

### Requirement: Explicit Android foreground service execution
On Android, granted background work SHALL use an application-declared foreground service with its declared foreground-service type, required permissions, and a user-visible ongoing notification. Missing declarations or permissions, an unavailable activity context, or a rejected service start MUST return a structured error; stopping the last active lease SHALL stop the service and remove its notification.

#### Scenario: Foreground service starts
- **WHEN** an application with a declared foreground service and required permissions acquires background execution while allowed to start a foreground service
- **THEN** the service starts with an ongoing notification using supplied or default text, and the call returns a lease with mode `:foreground_service`

#### Scenario: Foreground service cannot start
- **WHEN** the required manifest service, foreground-service type permission, or activity context is missing, or Android rejects the foreground-service start
- **THEN** the call returns a structured error and no lease is created

#### Scenario: Last lease stops the service
- **WHEN** multiple leases are active and each is released in turn
- **THEN** the service and notification remain while any lease is active and stop only after the final lease is released

### Requirement: Lease lifecycle isolation and idempotent release
Each acquisition SHALL produce a distinct lease identifier. Releasing one lease MUST NOT end another active lease, and releasing an expired or already-released lease MUST be safe and idempotent. Expiration or asynchronous failure notifications SHALL include the affected lease identifier so callers can clean up only the matching lease.

#### Scenario: Two leases are active
- **WHEN** an application holds two active leases and releases one of them
- **THEN** only the released lease ends and the other lease remains active

#### Scenario: Release is repeated or races expiration
- **WHEN** an application releases a lease after it has expired or has already been released
- **THEN** the call returns `:ok` without crashing or double-stopping another task or service

### Requirement: Safe project background-mode defaults
Dala project generators and bundled example projects SHALL NOT declare iOS `audio` background mode by default. Documentation SHALL describe finite iOS tasks, Android foreground-service notifications, and explicit app-owned background modes, and SHALL NOT present silent audio as a keep-alive mechanism.

#### Scenario: Generating a new project
- **WHEN** a developer generates a new Dala project with default options
- **THEN** the generated iOS Info.plist does not contain `audio` in `UIBackgroundModes`

#### Scenario: Consulting background execution documentation
- **WHEN** a developer reads the bundled background execution guide and generated-project notes
- **THEN** the documentation states that indefinite silent-audio keep-alive is unsupported and explains the supported finite-task and foreground-service paths

### Requirement: Tooling uses the supported public contract
Developer tooling and benchmarks SHALL request background execution only through the supported public contract and SHALL surface unsupported or rejected acquisitions. Tooling MUST NOT invoke removed hidden keep-alive NIFs or promise locked-screen execution on iOS without a valid app-owned background mode.

#### Scenario: iOS battery benchmark without a valid background mode
- **WHEN** the iOS battery benchmark runs without an app-declared valid background mode
- **THEN** it does not start a silent-audio keep-alive and reports that the device must stay awake or the app must provide a legitimate background mode

#### Scenario: Android battery benchmark requests keep-alive
- **WHEN** the Android battery benchmark acquires background execution
- **THEN** it uses the public lease contract, reports acquisition failure instead of ignoring it, and releases the lease when the run finishes

#### Scenario: Benchmark preflight checks background support
- **WHEN** benchmark preflight verifies background support
- **THEN** it checks the current public or native background contract and does not require removed `background_keep_alive` or `background_stop` exports

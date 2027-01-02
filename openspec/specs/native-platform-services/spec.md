# Native Platform Services Specification

## Purpose

Defines the cross-platform contract for native device services (WiFi, Bluetooth Low Energy, Motion, and NFC) so availability, lifecycle, payloads, and asynchronous events behave consistently on iOS and Android and reach Elixir reliably.

## Requirements


### Requirement: Documented platform-service events reach Elixir with canonical payloads
The native layer SHALL deliver every documented platform-service event to the registered Elixir process using the documented message tuple and payload fields, preserving typed values and without requiring the caller to poll. Events SHALL include Bluetooth state/devices/connections/characteristics/notifications, WiFi state and scan results, combined motion samples, and NFC tags/errors.

#### Scenario: Bluetooth events are delivered
- **WHEN** a BLE adapter changes state, discovers a device, connects or disconnects, or completes a characteristic read/write/notification
- **THEN** Elixir receives `{:bluetooth, event, payload}` with the documented event atom and fields such as device id, name, RSSI, UUIDs, and value

#### Scenario: WiFi events are delivered
- **WHEN** WiFi connectivity changes or an Android WiFi scan completes
- **THEN** Elixir receives `{:wifi, :state_changed, %{connected: ..., ssid: ..., bssid: ..., ip: ...}}` or `{:wifi, :scan_result, [%{ssid: ..., bssid: ..., rssi: ..., security: ...}]}`

#### Scenario: Motion samples are delivered as one combined event
- **WHEN** motion updates are running and a sample is produced
- **THEN** Elixir receives one `{:motion, %{accel: %{x: _, y: _, z: _}, gyro: %{x: _, y: _, z: _}, timestamp: unix_ms}}` message per requested interval

#### Scenario: NFC events are delivered
- **WHEN** an NFC tag is read or scanning fails
- **THEN** Elixir receives `{:nfc, :tag, %{tech: ..., raw: ..., parsed: ...}}` or `{:nfc, :error, %{reason: ...}}`

### Requirement: Platform-service callbacks are safe on native threads
Callbacks from platform service threads SHALL be safe to invoke concurrently with start/stop operations and after the originating native call returns, SHALL drop safely when no dispatcher is registered, and SHALL reject malformed payloads without crashing or creating atoms from runtime data.

#### Scenario: Callback arrives before dispatcher is installed
- **WHEN** a native service callback fires while no Elixir dispatcher is registered
- **THEN** the callback is ignored safely and the process continues running

#### Scenario: Malformed callback payload
- **WHEN** a native callback carries malformed JSON, invalid UTF-8, or a null identifier
- **THEN** the event is dropped or delivered with safe empty/error fields and no crash occurs

#### Scenario: Concurrent service calls
- **WHEN** multiple service operations start, stop, or query state concurrently
- **THEN** shared callback and connection state remains consistent and the app does not crash

### Requirement: Bluetooth Low Energy lifecycle is deterministic and thread-safe
BLE scanning, connection, GATT, and notification operations SHALL enforce single active scan semantics, scope scan timeouts so an expired scan never stops a later scan, execute GATT callbacks safely, handle GATT/scan failures explicitly, and report adapter state changes. Invalid or unknown device identifiers and service/characteristic UUIDs MUST fail predictably rather than throwing or crashing.

#### Scenario: Scan timeout does not stop a later scan
- **WHEN** a scan with a timeout expires after a new scan has already started
- **THEN** the expired scan only cleans up its own generation and the newer scan remains active

#### Scenario: Duplicate scan request
- **WHEN** a scan is requested while a scan is already active
- **THEN** the request is handled deterministically without duplicate device callbacks or a leaked scan callback

#### Scenario: GATT operation reports status
- **WHEN** a connect, service discovery, characteristic read/write, descriptor write, or subscription completes with a non-success status
- **THEN** an error/connect-failed event or documented error result is produced instead of silent success

#### Scenario: Notification callback is delivered once
- **WHEN** a subscribed characteristic notifies once
- **THEN** Elixir receives exactly one `:notification_received` event with the characteristic value

#### Scenario: Adapter state changes
- **WHEN** Bluetooth powers on, powers off, becomes unauthorized, or becomes unsupported
- **THEN** Elixir receives a `:state_changed` event whose state matches the platform adapter state

#### Scenario: Invalid device operation
- **WHEN** a connect, disconnect, or characteristic operation references a malformed or unknown device identifier
- **THEN** the operation fails safely with an error result and does not throw an uncaught exception

### Requirement: Motion sampling honors requested sensors and interval
Motion updates SHALL emit a single combined sample per schedule tick containing the requested accelerometer and gyroscope axes, using zero values for an unrequested sensor, and SHALL timestamp samples with Unix milliseconds. The requested interval MUST be honored, and stopping updates SHALL be idempotent without null-pointer or cancellation defects.

#### Scenario: Both sensors requested
- **WHEN** motion updates are started for accelerometer and gyroscope at a requested interval
- **THEN** each tick emits one combined sample with both sensor maps and a Unix-ms timestamp at approximately the requested interval

#### Scenario: Single sensor requested
- **WHEN** motion updates are started for only one sensor
- **THEN** the other sensor map contains zero values and no separate callback is emitted for it

#### Scenario: Stop before start or double stop
- **WHEN** motion updates are stopped while not running or stopped twice
- **THEN** the call succeeds as a safe no-op and no crash occurs

### Requirement: NFC scanning handles NDEF payloads and cancellation safely
NFC scanning SHALL extract NDEF payload text/URL safely from supported tag data, report a technology identifier and raw payload string, remain safe for malformed or empty tags, keep scan lifecycle state consistent across repeated scans, and treat user/system cancellation as normal completion rather than an error.

#### Scenario: NDEF URL tag
- **WHEN** an NDEF tag containing a URL is read
- **THEN** Elixir receives `{:nfc, :tag, %{tech: ..., raw: "https://...", parsed: ...}}` with a UTF-8 raw payload

#### Scenario: Empty or malformed tag
- **WHEN** an NFC tag has no parseable text/URL payload or malformed NDEF bytes
- **THEN** the tag event is delivered with safe empty/raw fields or a documented error, and the app does not crash

#### Scenario: User cancels NFC scan
- **WHEN** the user or system cancels the NFC reader session
- **THEN** scanning ends without delivering an error event and a subsequent scan can start normally

#### Scenario: Repeated NFC scans
- **WHEN** NFC scanning is stopped and started again
- **THEN** state is reset so the second scan behaves consistently on both platforms

### Requirement: WiFi state and scan behavior is safe and explicit
WiFi state queries SHALL return the documented disconnected map when unavailable or unset, payload JSON SHALL escape network names and addresses correctly, and Android WiFi scans SHALL unregister their receiver when complete and deliver scan results or explicit failure events. Platforms without public WiFi scanning support SHALL report an explicit unsupported result rather than silently doing nothing.

#### Scenario: Disconnected or unavailable WiFi
- **WHEN** WiFi is disconnected, disabled, or the platform context is unavailable
- **THEN** the current-network query returns a well-formed disconnected map without throwing

#### Scenario: SSID requires JSON escaping
- **WHEN** the connected network name or address contains quotes, backslashes, or control characters
- **THEN** the emitted JSON remains valid and the decoded SSID/BSSID match the original values

#### Scenario: Android scan completes
- **WHEN** an Android WiFi scan finishes
- **THEN** the scan receiver is unregistered and Elixir receives a single `:scan_result` list or an explicit error event

#### Scenario: WiFi scan unsupported on iOS
- **WHEN** a WiFi scan is requested on iOS
- **THEN** the API returns/reports an explicit unsupported result without crashing or leaking state

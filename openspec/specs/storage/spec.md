# Storage Specification

## Purpose

Define how Dala exposes app-local and platform storage to applications: named storage locations, safe file and blob operations, and asynchronous storage/file-picker result delivery across platforms and host/test environments.

## Requirements

### Requirement: Public storage API and named locations
Dala SHALL expose the documented `Dala.Storage` API while keeping `Dala.Storage.Storage` compatible. Core locations SHALL include `:temp`, `:documents`, `:cache`, and `:app_support`; platform modules SHALL expose platform locations (`:icloud` on Apple, external directories on Android) and report unavailable locations explicitly.

#### Scenario: Resolving a documented location
- **WHEN** an application resolves `:documents` through the public storage API
- **THEN** it returns an absolute path to a directory that exists or has been created

#### Scenario: Unknown location
- **WHEN** an application requests a location atom outside the supported set
- **THEN** the tuple-returning resolver returns `{:error, :unknown_location}` and the raising variant raises `ArgumentError` naming the unknown location

#### Scenario: Apple iCloud unavailable
- **WHEN** `Dala.Storage.Apple.dir(:icloud)` is called on a device where iCloud is unavailable
- **THEN** it returns `nil` without raising

### Requirement: Safe location-relative path handling
Path-taking storage operations SHALL accept absolute paths or `{location, relative_path}` pairs, resolving relative paths under the named location root. Resolution MUST reject absolute relative segments, `.`/`..` traversal escaping the root, and invalid path types with `{:error, :invalid_path}` instead of touching files outside the location.

#### Scenario: Location-relative read and write
- **WHEN** an application writes and reads `{:documents, "notes/day-1.txt"}`
- **THEN** the file is created under the resolved `:documents` directory and its contents round-trip

#### Scenario: Traversal rejected
- **WHEN** a relative path contains `..` segments that escape the location root or is itself an absolute path
- **THEN** the operation returns `{:error, :invalid_path}` and no file is read, written, or deleted

### Requirement: Deterministic off-device location fallback
When the native storage directory backend is unavailable (host tests, local development, or a missing NIF), core locations SHALL resolve to a deterministic writable base directory that can be overridden by configuration or environment, with parent directories created as needed. Location resolution and file operations MUST return documented errors or fall back without raising `IO.iodata_to_binary/1` or `:nif_not_loaded` crashes.

#### Scenario: Location resolution without native backend
- **WHEN** `:documents` is resolved in a test environment where the storage NIF is not loaded
- **THEN** it returns a writable host path under the configured fallback root and directory creation succeeds

#### Scenario: Missing native capability is explicit
- **WHEN** a storage operation requires an unavailable native capability on a device
- **THEN** it returns or delivers a documented `{:error, reason}` result instead of crashing the caller

### Requirement: Consistent file operations and error contracts
Storage file operations SHALL preserve their documented return contracts (`{:ok, value}` or `{:error, posix}`; delete returns `:ok` or `{:error, posix}`), create parent directories where documented, expose existing metadata (`info`, `stat`, `size`, `exists?`), and consistently accept the documented path input forms. Copy/move/export SHALL create missing destination directories when documented and MUST not report success for failed writes.

#### Scenario: File lifecycle round-trip
- **WHEN** an application creates, writes, appends, reads, stats, copies, moves, lists, and deletes a file under a location
- **THEN** each step returns its documented success value and the final file state matches the operations

#### Scenario: Error propagation
- **WHEN** an operation targets a missing file or an unwritable path
- **THEN** it returns the underlying POSIX error tuple rather than raising or returning a bare error atom

### Requirement: Asynchronous storage and file-picker delivery
`Dala.Storage.Files.pick/2`, `Dala.Storage.Apple.save_to_photo_library/2`, and `Dala.Storage.Android.save_to_media_store/3` SHALL capture the calling screen/process and deliver documented result messages to it without depending on silent native log stubs or crashing when a backend is unavailable. Unavailable backends MUST deliver a documented error message or return a structured error instead of raising.

#### Scenario: File picker success
- **WHEN** a screen calls `Dala.Storage.Files.pick(socket, types: ...)` and the user selects files
- **THEN** the call returns the socket and the calling screen process receives `{:files, :picked, items}` with each item's path/name/mime/size fields

#### Scenario: File picker cancellation or error
- **WHEN** the user cancels the picker or the native picker fails
- **THEN** the calling process receives `{:files, :cancelled}` or `{:files, :error, reason}` and the screen remains alive

#### Scenario: Saving to media library fails
- **WHEN** `Dala.Storage.Android.save_to_media_store/3` or `Dala.Storage.Apple.save_to_photo_library/2` fails on an unsupported or invalid file
- **THEN** the calling process receives `{:storage, :error, operation, reason}` instead of a silent no-op

### Requirement: Blob lifecycle and safe invalid handles
The blob API SHALL document and use `Dala.Storage.Blob`, support creating, slicing, base64-encoding, and writing blobs to files, and provide an explicit release operation that frees native memory. Operations on released, unknown, or out-of-range blob references MUST return documented `nil` or `{:error, reason}` values without crashing the VM, and released references MUST NOT be reused.

#### Scenario: Blob round-trip and release
- **WHEN** an application creates a blob, slices it, converts it to base64, writes it to a file, and releases it
- **THEN** all operations succeed with the expected bytes and releasing the reference frees its backing data

#### Scenario: Invalid or released blob reference
- **WHEN** an application slices, encodes, writes, or releases an unknown or already-released blob reference
- **THEN** the call returns the documented safe error/nil result and does not allocate a new blob or crash

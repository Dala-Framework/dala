# Proposal

## Why

`Dala.Platform.Background` claims to keep apps alive through a silent iOS audio session, a technique App Review commonly rejects for apps that do not actually play audio. The current native calls are no-ops returning `:ok`, templates unconditionally declare `UIBackgroundModes` `audio`, and documentation and benchmarks still describe the silent-audio trick, so apps receive a false success signal while shipping an App Store review risk.

## What Changes

- Replace the deceptive indefinite keep-alive API with a platform-sanctioned background execution contract: bounded iOS background tasks and explicit Android foreground-service execution with a user-visible notification.
- **BREAKING**: remove `Dala.Platform.Background.keep_alive/0,1` and `stop/0,1` in favor of lease-based `acquire/1` and `release/1` calls returning structured `{:ok, lease}` / `{:error, reason}` results and lease events.
- Implement real iOS and Android native behavior behind the NIFs; unsupported hosts, missing configuration, permissions, or NIF failures return structured errors instead of `:ok` or a crash.
- On iOS, use the system finite background-task mechanism; on Android, use the app-declared foreground service with its declared foreground-service type and required permissions. Lease release cleans up the native task, service, and notification.
- Remove the unconditional `audio` background mode from generated project and example Info.plists; apps opt in explicitly only when they genuinely play background audio.
- Update guides, changelog, and AGENTS references, plus coordinated `dala_dev` battery benchmarks/preflight and `dala_new` templates, to use the public contract and stop referencing silent-audio keep-alive.

## Capabilities

### New Capabilities

- `background-execution`: platform-sanctioned background execution leases, truthful capability and error reporting, lease lifecycle and events, and safe project background-mode defaults.

### Modified Capabilities

<!-- None. -->

## Impact

- `dala`: `lib/dala/platform/background.ex`, `lib/dala/platform/native.ex`, Rust NIFs under `native/dala_nif/src/`, platform tests and stubs, `guides/device_capabilities.md`, setup/verification/publishing docs, `examples/verify_app` iOS plist and Android service.
- `dala_new`: iOS Info.plist template, Android foreground-service and bridge templates, generator tests.
- `dala_dev`: iOS/Android battery benchmark tasks and bench preflight checks.
- Existing apps using `keep_alive`/`stop` must migrate to the lease API and remove `audio` from `UIBackgroundModes` unless they actually play background audio. Release notes must call out the breaking API change and cross-repo version coordination.

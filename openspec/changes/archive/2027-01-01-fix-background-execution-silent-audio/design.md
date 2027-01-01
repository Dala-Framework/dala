# Design

## Context

See `proposal.md` for motivation and `specs/background-execution/spec.md` for the behavior contract.

Current state observed in the codebase:

- `Dala.Platform.Background` exposes `keep_alive/0,1` and `stop/0,1` returning `:ok`, while the Rust NIFs in `native/dala_nif/src/nifs/device_extra.rs` are no-ops that return `:ok` on every platform.
- `Dala.Platform.Native` declares `background_keep_alive/0` and `background_stop/0`; there is no iOS bridge implementation.
- Android foreground-service Kotlin code exists in `examples/verify_app` and the `dala_new` template, with `dataSync` service type and manifest permissions, but no current native NIF call reaches it.
- `examples/verify_app/ios/Info.plist` and `dala_new/priv/templates/dala.new/ios/Info.plist.eex` both unconditionally declare `UIBackgroundModes` `audio`.
- `guides/device_capabilities.md`, `dala_dev` battery benchmarks, and `dala_dev` bench preflight still describe or invoke the silent-audio keep-alive.

Constraints:

- `UIApplication` background-task APIs must run on the main thread and are finite by platform policy; Dala cannot manufacture indefinite iOS execution.
- Android foreground services require a declared service type, permissions, an ongoing notification, and are subject to background-start restrictions (Android 12+) and type-specific permissions (Android 14+).
- Native-to-BEAM callbacks must not retain terms across NIF calls; use the existing `OwnedEnv` callback pattern in `native/dala_nif/src/callbacks.rs`.
- Changes span `dala`, `dala_new`, and `dala_dev` and must be released in a coordinated way.

## Goals / Non-Goals

**Goals:**

- Remove every silent-audio keep-alive path and misleading API/doc/template claim.
- Provide one honest cross-platform lease API with structured success and failure results.
- Implement real finite background tasks on iOS and real foreground-service control on Android.
- Make lease release idempotent and isolate multiple leases.
- Ensure new generated projects and examples do not ship an unused iOS `audio` background mode.
- Keep developer benchmarks on the public contract.

**Non-Goals:**

- Providing indefinite background execution on iOS without a valid app-owned background mode.
- Implementing or wrapping `BGTaskScheduler`, background `URLSession`, location background updates, or background audio itself; apps use those platform APIs directly when justified.
- Automatically adding or editing `UIBackgroundModes` for an app's genuine audio/location/etc. use case.
- Changing Android foreground-service use cases beyond the declared service type and permissions supplied by the app/template.
- Adding a general background job scheduler or wake-up framework.

## Decisions

### 1. Replace indefinite keep-alive with explicit leases

Replace `Dala.Platform.Background.keep_alive/0,1` and `stop/0,1` with:

```elixir
@type mode :: :finite_task | :foreground_service

Dala.Platform.Background.acquire(opts \\ [], native \\ default_native())
# => {:ok, %{id: non_neg_integer(), mode: mode()}} | {:error, reason()}

Dala.Platform.Background.release(lease_id, native \\ default_native())
# => :ok
```

`opts` accepts `:name` (binary task label, default `"Dala background task"`) and optional `:notification` map with `:title` and `:body` binaries for Android. Malformed options return `{:error, :invalid_request}`. The Elixir wrapper validates options, passes the caller pid for native notifications, and normalizes a missing/unloaded NIF or undefined native function to `{:error, :unsupported}` rather than crashing or returning `:ok`.

`release/1` accepts the lease id, is idempotent for expired, already-released, or unknown ids, and returns `:ok`. Invalid input returns `{:error, :invalid_request}`.

Normalized error reasons:

- `:invalid_request` — malformed options or lease id.
- `:unsupported` — host platform, missing native implementation, or missing platform API.
- `:not_configured` — Android bridge/service/activity context unavailable, or required declaration absent.
- `:permission_denied` — OS/security rejection due to missing foreground-service permission.
- `:unavailable` — platform refused the mechanism (for example background-start restriction) or could not create a finite task.

Alternatives considered:

- Keeping `keep_alive`/`stop` names: rejected because "keep alive" promises indefinite lifetime that iOS cannot grant and hides the finite/foreground distinction.
- Having `acquire` return only the lease id: rejected because callers need to know whether the lease is finite and must handle expiration.
- Keeping a no-op fallback returning `:ok`: rejected because it recreates the false success that hides broken background execution.

### 2. Native NIF contract and shared lease bookkeeping

Replace the old native functions with:

- `background_acquire(name, notification_title, notification_body, owner_pid)` → `{:ok, lease_id, mode}` or `{:error, reason}`.
- `background_release(lease_id)` → `:ok`.

Delegate platform-independent concerns to a shared Rust module (for example `native/dala_nif/src/background.rs`): atomic lease-id allocation, lease registry, Android reference counting, owner pid storage, and removal helpers. Platform modules only perform the iOS/Android OS calls. This makes lease isolation, unknown-id release, and refcount behavior testable with `cargo test` on the host.

On non-iOS/Android targets, `background_acquire` returns `{:error, :unsupported}`. `background_release` is a no-op returning `:ok`.

Native-to-BEAM notifications target the acquiring process:

- `{:background, :expired, lease_id}` when a finite task reaches OS expiration.
- `{:background, :failed, lease_id, reason}` when an accepted Android service later reports an asynchronous start/runtime failure.

Delivery follows the existing `callbacks.rs` pattern: build the message with `OwnedEnv` and send it to a stored `LocalPid`; never retain BEAM terms across native threads. Add a target-specific send helper instead of routing through the global device dispatcher, so the event reaches the process that acquired the lease. Dead owner pids are ignored.

### 3. iOS uses finite `UIApplication` background tasks

For each acquire, call `beginBackgroundTaskWithName:expirationHandler:` on `UIApplication.sharedApplication` on the main thread using the existing Objective-C runtime helpers in `native/dala_nif/src/ios.rs` and the main-thread dispatch helper. Store the returned task identifier with the lease.

- Return `{:ok, lease_id, :finite_task}` only when the OS returns a valid task identifier; otherwise return `{:error, :unavailable}`.
- The expiration handler removes the lease from the registry, dispatches `endBackgroundTask:` on the main thread, and sends `{:background, :expired, lease_id}` to the owner.
- Explicit release dispatches `endBackgroundTask:` on the main thread and removes the lease without emitting an expiration event.
- Do not create or activate an `AVAudioSession`, do not play silent audio, and do not read or write `UIBackgroundModes`.
- Apps that genuinely need to continue in the background (real audio playback, location, etc.) must declare and operate that platform capability themselves. `acquire` still provides only the finite system task allowance.

Alternatives considered: `BGTaskScheduler` is for deferred, system-scheduled work, not an immediate keep-alive; background `URLSession` is specific to networking. Both remain app-owned platform APIs outside this module. A silent audio session is rejected outright.

### 4. Android controls an explicitly declared foreground service

On Android, acquisition starts the app's foreground service through the JNI bridge:

- Update `DalaBridge` (template and example app) with static methods to start the service with task name and notification title/body, and to stop it, returning a structured status string or error code that Rust maps to the normalized reasons.
- Update `BeamForegroundService` / its template to use intent extras for notification text, set up the low-importance channel, call `startForeground` with the declared service type, and stop/remove the notification on stop. Use `START_NOT_STICKY` so the OS does not resurrect a service after the BEAM lease is gone.
- Keep the generated manifest declarations (`FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_DATA_SYNC`, service with `foregroundServiceType="dataSync"`) and document that apps using another use case must declare a matching type and type-specific permission.
- Bridge checks missing activity context, missing service method/class, and catches `SecurityException`/`IllegalStateException`/foreground-start restriction failures, mapping them to `:not_configured`, `:permission_denied`, or `:unavailable`.
- If `startForeground` fails asynchronously in `onStartCommand`, the service stops itself and reports failure through the bridge so native can remove the lease and emit `{:background, :failed, lease_id, reason}` to its owner.
- Native reference-counts active Android leases: the first lease starts the service; releasing a lease only stops the service and removes the notification when no active Android leases remain.
- Return mode `:foreground_service`.

Alternatives considered: a bound service or `WorkManager` do not provide immediate indefinite BEAM process execution and would change app lifecycle semantics. A background thread without a service is killed with the process. The foreground service is the sanctioned Android mechanism already partially present in templates.

### 5. Remove audio background mode from default project configuration

- Delete the `UIBackgroundModes` `audio` block from `dala_new/priv/templates/dala.new/ios/Info.plist.eex` and `examples/verify_app/ios/Info.plist`.
- Do not generate an audio background-mode option automatically; apps with genuine background audio add the key explicitly and configure real audio playback.
- Rewrite `guides/device_capabilities.md` background section around `acquire`/`release`, finite iOS tasks, Android notifications/permissions, error handling, and migration from `keep_alive`/`stop`. Add an explicit note that silent-audio keep-alive is unsupported and rejected by App Review.
- Audit `AGENTS.md`, `CHANGELOG.md`, device verification docs, and template comments for stale silent-audio/keep-alive references and update them. `CHANGELOG.md` records the breaking API and migration.

### 6. Update `dala_dev` tooling to the public contract

- `dala.battery_bench_ios.ex`: remove the silent-audio keep-alive RPC and its `--no-keep-alive` silent-audio semantics. The benchmark runs only with the device awake/foreground unless the benchmarked app supplies a legitimate app-owned background mode; otherwise it reports that limitation instead of faking keep-alive.
- `dala.battery_bench_android.ex`: acquire a lease over RPC via `Dala.Platform.Background.acquire/1` with notification text, abort or report clearly on `{:error, reason}`, and release the lease at collection/shutdown.
- `DalaDev.Bench.Preflight`: replace the `background_keep_alive/0` export check with a check compatible with the new contract (public API availability and/or new native exports), and update preflight docs/tests.
- Apply TDD for all changed public functions and update help text at the same time.

## Risks / Trade-offs

- [iOS grants only a short finite extension] → Make the mode explicit in the lease, document that indefinite iOS keep-alive is unsupported, and direct long-running apps to valid app-owned background modes. Handle expiration events and clean up task identifiers.
- [Android foreground-service start is restricted, especially from background or on newer API levels] → Return structured errors, test on recent emulator/device, require app-declared type/permission, and keep notification visible. Do not retry automatically or return success when start is rejected.
- [Native UIApplication/ObjC calls on the wrong thread can hang or crash] → Perform all background-task lifecycle calls on the main thread and keep expiration callbacks non-blocking; verify via unit and device tests.
- [Removing the API breaks existing code] → Marked **BREAKING** in proposal/changelog, provide migration examples, and update all in-repo callers/tests/stubs. Coordinate release versions across `dala`, `dala_new`, and `dala_dev`.
- [Old generated Android projects lack the new bridge methods] → Map missing bridge methods to `:not_configured` with actionable docs; regenerate or update the bridge/service template.
- [Simulators may not reproduce iOS expiration timing and App Review is external] → Verify what is reproducible on simulator/emulator/device, record limitations in the verification matrix, and verify the App Store-facing plist change in generated projects and builds.
- [Multiple lease cleanup bugs could stop another caller's work] → Keep lease ids and Android refcount in one shared Rust registry with unit tests for isolation and idempotent release.

## Migration Plan

1. Implement runtime, native, template, and tooling changes together in `dala`, `dala_new`, and `dala_dev`; run all repo tests, `mix format`, `mix credo --strict`, Rust tests, and generator checks before release.
2. In existing apps, replace `Background.keep_alive()` with:

   ```elixir
   case Dala.Platform.Background.acquire(name: "sync") do
     {:ok, %{id: id, mode: mode}} -> # store id; handle expiration events
     {:error, reason} -> # adjust behavior for this platform/configuration
   end
   ```

   and replace `Background.stop()` with `Background.release(id)`. Handle `{:background, :expired, id}` by checkpointing/ending work, and remove `audio` from `UIBackgroundModes` unless the app genuinely plays background audio and configures real audio playback.
3. For iOS work requiring longer than the finite extension, adopt a legitimate platform mechanism owned by the app; do not restore a silent-audio workaround.
4. Rollback is a coordinated revert of runtime/native/template/tooling changes. There is no persisted data migration; previously returned `:ok` leases held no native state.

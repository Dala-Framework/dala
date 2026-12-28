# Device Setup and Diagnostics

Use this guide to check/fix project-level platform requirements (permissions, plist entries, native wiring) and to diagnose runtime capability availability.

> Scope: this is **feature setup** (Bluetooth/WiFi/storage) for a Dala project. For physical-device provisioning/signing, see [ios_physical_device.md](ios_physical_device.md). For first-time install/deploy, see [getting_started.md](getting_started.md).

Dala provides a feature-oriented setup model via `Dala.Setup` for checking and applying platform project requirements and for diagnosing runtime capability availability.

## Feature checks and fixes

`Dala.Setup` exposes `requirements/1`, `check/2`, and `apply/2` for the built-in features `:bluetooth`, `:wifi`, and `:storage` (or `:all`).

```elixir
{:ok, result} =
  Dala.Setup.check(:bluetooth, project_root: File.cwd!(), platform: :all, scope: :project)

result.status
#=> :ok | :missing | :unsupported | :error

{:ok, result} = Dala.Setup.apply(:storage, project_root: File.cwd!(), platform: :ios)
result.applied
result.errors
```

Each result contains per-requirement maps with `:id`, `:feature`, `:platform`, `:scope`, `:status`, `:detail`, and `:fix`. Unknown feature names return `{:error, {:unknown_feature, feature}}`.

Options:

- `:project_root` — target project directory (defaults to `Application.get_env(:dala, :project_root)` or `File.cwd!()`)
- `:platform` — `:ios`, `:android`, or `:all`
- `:scope` — `:project`, `:runtime`, or `:all`
- `:check_only` — when passed to `apply/2`, skip writes and return the current check result

### Built-in requirements

- **`:bluetooth`** — runtime Bluetooth availability, iOS Xcode project/Bluetooth source files/Info.plist keys, Android permissions/BLE feature/DalaBridge file/init call
- **`:wifi`** — runtime WiFi availability, iOS local network Info.plist keys, Android WiFi permissions
- **`:storage`** — runtime core location resolution/writability, iOS `UIFileSharingEnabled` and `NSPhotoLibraryAddUsageDescription`, Android `WRITE_EXTERNAL_STORAGE` with `maxSdkVersion="28"`

Checks and applies are idempotent. Check mode is read-only, and setup automation targets the current user project rather than the Dala dependency directory. Packaged setup assets live under `priv/setup/` (with `scripts/ios_setup.sh` and `scripts/android_setup.sh` compatibility wrappers in the repository).

## Mix task

```bash
mix dala.setup_bluetooth_wifi                 # check/apply Bluetooth + WiFi for both platforms
mix dala.setup_bluetooth_wifi --platform ios  # iOS only
mix dala.setup_bluetooth_wifi --check         # read-only check
mix dala.setup_bluetooth_wifi --feature storage
mix dala.setup_bluetooth_wifi --feature all
```

The task preserves `--platform`, `--check`, `--dry-run`, `--verbose`, and `--no-color`, and also understands `--feature` and `--project-root`.

## Runtime diagnostics

Existing runtime helpers remain available:

```elixir
Dala.Setup.check_bluetooth()
Dala.Setup.check_wifi()
Dala.Setup.ensure_bluetooth_permissions(socket)
Dala.Setup.ensure_wifi_permissions(socket)

diag = Dala.Setup.diagnostic()
Dala.Setup.print_diagnostic()
```

`diagnostic/0` reports Bluetooth, WiFi, and storage location availability/writability. Runtime setup modules use runtime-safe output (`IO.puts/1`/Logger), not Mix APIs, and report unavailable native capabilities as structured `:error`/`:unsupported` results instead of raising.


## Related guides

- [getting_started.md](getting_started.md) — project creation and first deploy.
- [ios_physical_device.md](ios_physical_device.md) — iOS provisioning/signing.
- [troubleshooting.md](troubleshooting.md) — setup/deploy errors.

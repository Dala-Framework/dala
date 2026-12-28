# Device Verification Run — 2026-12-28 — CubDB persistence (SQLite → CubDB)

## Scope

Verify the `replace-sqlite-with-cubdb` change on real device targets:

- Default persistence works with CubDB (pure Elixir) on iOS simulator and Android emulator.
- Rock Paper Scissors history persists newest-first across app restart.
- Native builds and device artifacts contain no SQLite/exqlite NIF files or symbols.
- An existing SQLite `app.db` is left untouched.

## Targets

| Target | Identity | OS | App |
|---|---|---|---|
| iOS simulator | iPhone 16 Pro — `DAE36FDD-D7E9-4A87-B055-769F51B08B04` | iOS 18.5 | `com.example.verify_app` |
| Android emulator | `emulator-5554` — `sdk_gphone64_arm64` / Pixel_9_Pro | Android 16 (API 36) | `com.example.verify_app` |

## Build / deploy commands and evidence

- iOS native rebuild + launch + deploy:
  `mix dala.deploy --native --device dae36fdd` (from `examples/verify_app`)
  → `✓ iOS native build complete`, installed on simulator, pushed 1824 BEAMs.
  Log: `/tmp/verify_ios_cubdb_deploy.log`.
- Android native rebuild + launch + deploy (after deleting stale
  `android/app/.cxx` and `android/app/build`, and uninstalling the old APK):
  `mix dala.deploy --native --device emulator-5554`
  → Gradle `BUILD SUCCESSFUL`, APK installed, pushed 1824 BEAMs.
  Log: `/tmp/verify_android_cubdb_deploy2.log`.

## CubDB persistence results

### iOS simulator

Played two rounds via `Dala.Test` against
`verify_app_ios_dae36fdd@127.0.0.1` (cookie `dala_secret`):

```
initial_rounds=0
round1=paper|scissors|loss|~N[2026-12-28 01:02:35]
round2=rock|scissors|win|~N[2026-12-28 01:02:34]
rounds_count=2
```

Restarted the app (`xcrun simctl terminate` then
`SIMCTL_CHILD_DALA_SIM_RUNTIME_DIR=~/.dala/runtime/ios-sim xcrun simctl launch`),
then re-opened `VerifyApp.ListScreen` via `Dala.Test`:

```
round1=paper|scissors|loss|~N[2026-12-28 01:02:35]
round2=rock|scissors|win|~N[2026-12-28 01:02:34]
rounds_count=2
```

- Newest-first ordering preserved across restart (`paper` before `rock`).
- Store file present at simulator app data `.../cubdb/0.cub`.
- Pre-existing `app.db` remained untouched (`mtime` Dec 27 19:55; CubDB store is
  in its own `cubdb/` directory).
- Evidence: `/tmp/ios_rounds_play.out`, `/tmp/ios_rounds_check.out`.

### Android emulator

Played two rounds via `Dala.Test` against
`verify_app_android_emulator36x3x10x0@127.0.0.1` (derived cookie
`2BC07EDA82F89ED1E738900104BF7538`):

```
initial_rounds=0
round1=paper|rock|win|~N[2026-12-28 01:05:31]
round2=rock|scissors|win|~N[2026-12-28 01:05:29]
rounds_count=2
```

Restarted the app (`mix dala.connect --no-iex --cookie …` restarts the app on
the device), then re-opened `VerifyApp.ListScreen` via `Dala.Test`:

```
round1=paper|rock|win|~N[2026-12-28 01:05:31]
round2=rock|scissors|win|~N[2026-12-28 01:05:29]
rounds_count=2
```

- Newest-first ordering preserved across restart.
- Store file present at `files/cubdb/0.cub` on the device.
- Evidence: `/tmp/android_rounds_play.out`, `/tmp/android_rounds_check2.out`.

## No SQLite NIF / exqlite artifacts

- Host Android build tree (`examples/verify_app/android`) after clean rebuild contains
  no `sqlite`/`exqlite` files; built `app-debug.apk` contains no
  `libsqlite3_nif.so` and no `sqlite3_nif`/`exqlite` strings in
  `lib/arm64-v8a/libverifyapp.so`.
- Android device `files/otp/verify_app` contains CubDB BEAMs and no
  `sqlite`/`exqlite` files.
- iOS simulator runtime `~/.dala/runtime/ios-sim/otp/verify_app` contains
  CubDB BEAMs (`Elixir.VerifyApp.DB.beam`, `Elixir.VerifyApp.Rounds.beam`,
  `Elixir.CubDB.*`) and no `sqlite`/`exqlite` files.
- `nm` on the installed iOS `VerifyApp` binary reports no `sqlite3_nif` /
  `exqlite` symbols.
- Rust `driver_tab_ios` has no `sqlite3_nif_nif_init` entry or SQLite feature
  flag (single 11-entry static NIF table); `cargo check` passes for both
  `ios/rust` and `native/dala_beam`.

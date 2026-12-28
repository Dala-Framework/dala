# Proposal

## Why

`mix dala.deploy --platform ios --native --device <sim-udid>` fails at link time for the iOS simulator build because `examples/verify_app/ios/build.sh` cannot find the built Dala NIF staticlib and silently continues without it. The app never bundles/installs/launches, and the linker fails with undefined symbols (`_dala_send_tap`, `_dala_send_change_*`, `_dala_handle_back`, `_dala_notify_color_scheme`, `_dala_deliver_webview_*`, `_dala_send_component_event`, `_dala_set_startup_phase/_error`, `_dala_nif_nif_init`).

## What Changes

- Fix Dala NIF staticlib discovery in `examples/verify_app/ios/build.sh` so it finds the crate-local Cargo target output (`$DALA_DIR/native/dala_nif/target/aarch64-apple-ios-sim/release/libdala_nif.a`) in addition to the workspace-root target path it checks today.
- Make the NIF build/lookup failure loud: do not swallow cargo build errors or silently proceed when the required NIF archive is missing; fail with a clear error that points at the expected artifact path(s).
- Keep the existing workspace-root target path as a valid lookup location (this repo has a root Cargo workspace; packaged `deps/dala` does not include the root `Cargo.toml`, so the crate-local path is the one used in app deps).
- No intended behavior change to the successful build output; no API or runtime behavior change.

## Capabilities

### New Capabilities

<!-- None. -->

### Modified Capabilities

<!-- None. Build-script bug fix (tooling/build plumbing); no spec-level behavior
     change. skip_specs: true is set in .openspec.yaml. -->

## Impact

- Affected code: `examples/verify_app/ios/build.sh` (NIF build + lookup + link-arg selection).
- Affected workflow: `mix dala.deploy --platform ios --native --device <simulator>` for apps using this build script.
- Cross-repo note (out of scope for this change): `dala_new` templates / other generated app build scripts may carry the same lookup pattern and should be checked separately so newly generated projects do not regress.
- Observation (out of scope): the script currently ends at `Installing complete` and does not `simctl launch` the app; confirm the deploy flow's launch responsibility when implementing/verifying.

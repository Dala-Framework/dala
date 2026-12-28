# Tasks

## 1. Fix iOS NIF staticlib discovery

- [x] 1.1 Update the Dala NIF build/lookup block in `examples/verify_app/ios/build.sh` to check both crate-local (`$DALA_DIR/native/dala_nif/target/aarch64-apple-ios-sim/release/libdala_nif.a`) and workspace-root (`$DALA_DIR/target/aarch64-apple-ios-sim/release/libdala_nif.a`) candidate paths, select the first existing archive, and remove the swallowed cargo-build failure. Verify with `bash -n examples/verify_app/ios/build.sh` and by confirming the script contains both candidate paths and no `2>/dev/null || true` on the NIF cargo build.
- [x] 1.2 Make a missing NIF archive fail loudly before linking with a clear error listing the checked paths. Verify with a shell dry-run that points `DALA_DIR` at a temp dir containing no built archive (or by exercising the lookup logic) and confirms the script exits non-zero with the expected message instead of continuing to link.
- [x] 1.3 Confirm the fix resolves the reported deploy failure by running `mix dala.deploy --platform ios --native --device <booted-sim-udid>` (or the equivalent project deploy flow) and verifying link/install succeeds and the app launches on the simulator. Record any remaining launch gap separately if install succeeds but launch is not performed by this script.

## Workflow follow-up

- After verification, check `dala_new` templates / other generated iOS build scripts for the same NIF lookup pattern and track a cross-repo fix if present (out of scope for this change).
- Archive the change after the project's review requirements are satisfied.

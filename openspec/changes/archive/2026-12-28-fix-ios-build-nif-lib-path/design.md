# Design

## Context

`examples/verify_app/ios/build.sh` builds the Dala NIF staticlib for iOS simulator (`aarch64-apple-ios-sim`) from `$DALA_DIR/native/dala_nif` but looks for the produced archive only at `$DALA_DIR/target/aarch64-apple-ios-sim/release/libdala_nif.a` (lines ~190-195 in the script). Cargo target location depends on workspace layout:

- In this repo checkout, a root `Cargo.toml` defines a workspace (`members` includes `native/dala_nif`), so Cargo emits to `$DALA_DIR/target/<triple>/release/`.
- In a packaged/app-dep copy (`deps/dala`), the root `Cargo.toml` is not shipped (`mix.exs` package `files` do not include it), so Cargo emits to the crate-local `$DALA_DIR/native/dala_nif/target/<triple>/release/`.

The script also suppresses build/lookup errors (`2>/dev/null || true`) and leaves `RUST_NIF_LIB` empty, so linking proceeds without `-force_load libdala_nif.a` and fails later with undefined Dala symbols. See `proposal.md` for motivation.

## Goals / Non-Goals

**Goals:**
- Make NIF staticlib discovery succeed for both workspace-root and crate-local Cargo target layouts.
- Fail early and clearly when the NIF staticlib cannot be built or found.
- Keep the fix minimal and local to the existing NIF build/link block.

**Non-Goals:**
- Changing the simulator target triple, Rust flags, or link flags beyond selecting the discovered archive.
- Adding device-build support to this script (script is simulator-only by design).
- Fixing `dala_new` templates or other app copies of the script (cross-repo follow-up).
- Adding `simctl launch` / changing deploy-launch responsibility.

## Decisions

### 1. Check both target locations, crate-local first
- **Decision:** Resolve `RUST_NIF_LIB` by checking candidate paths in order: `$DALA_DIR/native/dala_nif/target/aarch64-apple-ios-sim/release/libdala_nif.a` (crate-local), then `$DALA_DIR/target/aarch64-apple-ios-sim/release/libdala_nif.a` (workspace-root). Use the first existing file.
- **Why:** Covers both real layouts. Crate-local first matches the reported failing case (`deps/dala`) and is also correct for standalone crate builds; workspace-root remains valid for repo checkouts.
- **Alternative considered:** Only add the crate-local path. Rejected because the repo-workspace case is valid today and should not regress.
- **Alternative considered:** Detect workspace by probing for root `Cargo.toml`. Rejected as extra logic for no benefit; probing both paths is simpler and transparent.

### 2. Fail loudly on build/lookup failure
- **Decision:** Do not suppress the NIF cargo build failure (`2>/dev/null || true` removed). After build, if no candidate archive exists, print the checked paths and exit non-zero before linking.
- **Why:** The NIF archive is required; continuing produces a misleading linker error far from the cause. A direct error names the missing artifact.
- **Alternative considered:** Keep soft-fail behavior. Rejected because it caused this bug to surface as undefined symbols.
- **Alternative considered:** Warn but continue. Rejected for the same reason; there is no supported link-without-NIF mode for this script.

### 3. Keep build command shape
- **Decision:** Keep the existing `cargo build --manifest-path native/dala_nif/Cargo.toml --target aarch64-apple-ios-sim --release --lib` invocation and `RUSTFLAGS` (they match the reported working build). Only change failure handling and artifact lookup.
- **Why:** Minimizes risk; the reported issue is discovery, not compilation.

## Risks / Trade-offs

- [Stricter failure breaks previously "lucky" partial builds] → Intended: a build that cannot locate the required NIF archive should fail before link. The error message will list checked paths to make remediation obvious.
- [Different Cargo target-dir configuration (`CARGO_TARGET_DIR`, `.cargo/config.toml`)] → Not handled; no evidence this script needs to support custom target dirs today. The explicit error will surface it if encountered.
- [Other copies of this script have the same bug] → Out of scope here; noted in proposal as cross-repo follow-up.

## Open Questions

<!-- None. The launch-after-install observation is out of scope and does not affect this fix. -->

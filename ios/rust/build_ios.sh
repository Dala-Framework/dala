#!/bin/bash
# build_ios.sh - Build Dala Rust static libraries for iOS.
#
# Usage:
#   ./build_ios.sh [--env ios-simulator|ios-device] [--arch auto|arm64|x86_64|universal]
#                  [--target all|simulator|device] [--help]
#
# Defaults:
#   - No selector: builds all supported iOS targets (backward compatible).
#   - ios-simulator: host architecture (auto).
#   - ios-device: arm64.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUST_DIR="$SCRIPT_DIR"
DALA_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NIF_MANIFEST="$DALA_ROOT/native/dala_nif/Cargo.toml"

usage() {
    cat <<'USAGE'
Usage: build_ios.sh [options]

Options:
  --env <ios-simulator|ios-device>   Canonical build environment.
  --target <all|simulator|device>    Target selector (alias for --env/all).
  --arch <auto|arm64|x86_64|universal>
                                     Simulator architecture (default: auto).
  --help                             Show this help.

Defaults:
  No selector builds all supported iOS targets.
  ios-simulator defaults to host arch (arm64 on Apple Silicon, x86_64 on Intel).
  ios-device targets arm64.

Environment:
  DALA_BUILD_ENV       Fallback for --env.
  DALA_IOS_SIM_ARCH    Fallback for --arch when --env ios-simulator.
USAGE
}

die() {
    echo "Error: $*" >&2
    exit 1
}

ENV_NAME="${DALA_BUILD_ENV:-}"
ARCH="${DALA_IOS_SIM_ARCH:-auto}"
EXPLICIT_SELECTOR=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --env)
            [[ $# -ge 2 ]] || die "--env requires a value"
            ENV_NAME="$2"
            EXPLICIT_SELECTOR=1
            shift 2
            ;;
        --target)
            [[ $# -ge 2 ]] || die "--target requires a value"
            case "$2" in
                all) ENV_NAME=""; EXPLICIT_SELECTOR=0 ;;
                simulator) ENV_NAME="ios-simulator"; EXPLICIT_SELECTOR=1 ;;
                device) ENV_NAME="ios-device"; EXPLICIT_SELECTOR=1 ;;
                ios-simulator|ios-device) ENV_NAME="$2"; EXPLICIT_SELECTOR=1 ;;
                *) die "Unsupported --target '$2'. Supported: all, simulator, device, ios-simulator, ios-device" ;;
            esac
            shift 2
            ;;
        --arch)
            [[ $# -ge 2 ]] || die "--arch requires a value"
            ARCH="$2"
            shift 2
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            die "Unknown option '$1'. Run with --help for supported options."
            ;;
    esac
done

host_arch() {
    case "$(uname -m)" in
        arm64|aarch64) echo "arm64" ;;
        x86_64|amd64) echo "x86_64" ;;
        *) die "Unsupported host architecture '$(uname -m)'. Use --arch arm64|x86_64|universal." ;;
    esac
}

validate_arch() {
    case "$1" in
        auto|arm64|x86_64|universal) ;;
        *) die "Unsupported --arch '$1'. Supported: auto, arm64, x86_64, universal" ;;
    esac
}

validate_env() {
    case "$1" in
        ""|ios-simulator|ios-device) ;;
        *) die "Unsupported environment '$1'. Supported selectors: ios-simulator, ios-device" ;;
    esac
}

validate_arch "$ARCH"
validate_env "$ENV_NAME"

RUST_TARGETS=()
OUTPUT_TARGETS=()
BUILD_UNIVERSAL=0

if [[ -z "$ENV_NAME" ]]; then
    # Backward-compatible default: build all supported targets.
    RUST_TARGETS=("aarch64-apple-ios" "aarch64-apple-ios-sim" "x86_64-apple-ios")
    OUTPUT_TARGETS=("${RUST_TARGETS[@]}")
    BUILD_UNIVERSAL=1
elif [[ "$ENV_NAME" == "ios-device" ]]; then
    [[ "$ARCH" == "auto" || "$ARCH" == "arm64" ]] || die "ios-device supports only --arch auto|arm64"
    RUST_TARGETS=("aarch64-apple-ios")
    OUTPUT_TARGETS=("${RUST_TARGETS[@]}")
else
    # ios-simulator
    case "$ARCH" in
        auto) ARCH="$(host_arch)" ;;
    esac
    case "$ARCH" in
        arm64)
            RUST_TARGETS=("aarch64-apple-ios-sim")
            OUTPUT_TARGETS=("${RUST_TARGETS[@]}")
            ;;
        x86_64)
            RUST_TARGETS=("x86_64-apple-ios")
            OUTPUT_TARGETS=("${RUST_TARGETS[@]}")
            ;;
        universal)
            RUST_TARGETS=("aarch64-apple-ios-sim" "x86_64-apple-ios")
            OUTPUT_TARGETS=("${RUST_TARGETS[@]}")
            BUILD_UNIVERSAL=1
            ;;
    esac
fi

echo "Dala iOS Rust build"
echo "  env: ${ENV_NAME:-all(default)}"
echo "  arch: ${ARCH}"
echo "  targets: ${RUST_TARGETS[*]}"

for target in "${RUST_TARGETS[@]}"; do
    if ! rustup target list --installed | grep -q "^${target}$"; then
        echo "Installing Rust target: $target"
        rustup target add "$target"
    fi
done

build_launcher() {
    local target="$1"
    echo "Building launcher (libdala_beam_ios.a) for $target..."
    (cd "$RUST_DIR" && cargo build --target "$target" --release)
}

build_nif() {
    local target="$1"
    [[ -f "$NIF_MANIFEST" ]] || return 0
    echo "Building NIF (libdala_nif.a) for $target..."
    local nif_flags="${RUSTFLAGS:-}"
    case "$target" in
        *-ios-sim|x86_64-apple-ios)
            nif_flags="${nif_flags:+$nif_flags }-C link-arg=-undefined -C link-arg=dynamic_lookup"
            ;;
    esac
    (cd "$DALA_ROOT" && RUSTFLAGS="$nif_flags" cargo build --manifest-path "$NIF_MANIFEST" --target "$target" --release --lib)
}

for target in "${RUST_TARGETS[@]}"; do
    build_launcher "$target"
    build_nif "$target"
done

# Verify expected outputs.
for target in "${OUTPUT_TARGETS[@]}"; do
    launcher="$RUST_DIR/target/$target/release/libdala_beam_ios.a"
    [[ -f "$launcher" ]] || die "Missing launcher artifact for target '$target': $launcher"
    echo "Built: $launcher"

    if [[ -f "$NIF_MANIFEST" ]]; then
        nif_local="$DALA_ROOT/native/dala_nif/target/$target/release/libdala_nif.a"
        nif_workspace="$DALA_ROOT/target/$target/release/libdala_nif.a"
        if [[ -f "$nif_local" ]]; then
            echo "Built: $nif_local"
        elif [[ -f "$nif_workspace" ]]; then
            echo "Built: $nif_workspace"
        else
            die "Missing NIF artifact for target '$target'. Checked: $nif_local and $nif_workspace"
        fi
    fi
done

# Universal simulator library only when explicitly/all-targets requested.
UNIVERSAL_SIM="$RUST_DIR/target/universal-sim-libdala_beam_ios.a"
if [[ "$BUILD_UNIVERSAL" -eq 1 ]]; then
    SIM_ARM64="$RUST_DIR/target/aarch64-apple-ios-sim/release/libdala_beam_ios.a"
    SIM_X86_64="$RUST_DIR/target/x86_64-apple-ios/release/libdala_beam_ios.a"
    if [[ -f "$SIM_ARM64" && -f "$SIM_X86_64" ]]; then
        echo "Creating universal simulator library..."
        lipo -create "$SIM_ARM64" "$SIM_X86_64" -output "$UNIVERSAL_SIM"
        echo "Created universal simulator library: $UNIVERSAL_SIM"
    else
        die "Universal simulator requested but missing inputs: $SIM_ARM64 or $SIM_X86_64"
    fi
else
    echo "Skipping universal simulator library (not requested)."
fi

echo "iOS build complete."

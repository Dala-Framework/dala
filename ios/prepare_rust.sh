#!/bin/bash
# prepare_rust.sh - Build and stage Dala Rust libraries for local iOS builds.
#
# Usage:
#   ./prepare_rust.sh [--env ios-simulator|ios-device] [--arch auto|arm64|x86_64|universal]
#
# With no selector, builds all supported targets (backward compatible).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

die() {
    echo "Error: $*" >&2
    exit 1
}

usage() {
    cat <<'USAGE'
Usage: prepare_rust.sh [--env ios-simulator|ios-device] [--arch auto|arm64|x86_64|universal] [--help]

Builds Dala Rust libraries via ios/rust/build_ios.sh and copies selected artifacts into ios/Frameworks/.
No selector preserves the previous all-target behavior.
USAGE
}

ENV_NAME="${DALA_BUILD_ENV:-}"
ARCH_VALUE="${DALA_IOS_SIM_ARCH:-auto}"
PASSTHROUGH=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --env)
            [[ $# -ge 2 ]] || die "--env requires a value"
            ENV_NAME="$2"; PASSTHROUGH+=(--env "$2"); shift 2 ;;
        --arch)
            [[ $# -ge 2 ]] || die "--arch requires a value"
            ARCH_VALUE="$2"; PASSTHROUGH+=(--arch "$2"); shift 2 ;;
        --target)
            [[ $# -ge 2 ]] || die "--target requires a value"
            PASSTHROUGH+=(--target "$2")
            case "$2" in
                simulator) ENV_NAME="ios-simulator" ;;
                device) ENV_NAME="ios-device" ;;
                all) ENV_NAME="" ;;
                ios-simulator|ios-device) ENV_NAME="$2" ;;
            esac
            shift 2 ;;
        --help|-h)
            usage; exit 0 ;;
        *)
            die "Unknown option '$1' (use --help)" ;;
    esac
done

echo "=== Building Rust libraries for iOS ==="
"$SCRIPT_DIR/rust/build_ios.sh" "${PASSTHROUGH[@]}"

echo ""
echo "=== Copying libraries to Xcode project ==="
mkdir -p "$SCRIPT_DIR/Frameworks"

copy_required() {
    local src="$1" dst="$2" label="$3"
    [[ -f "$src" ]] || die "Missing $label: $src"
    cp "$src" "$dst"
    echo "✓ Copied $label"
}

DEVICE_LIB="$SCRIPT_DIR/rust/target/aarch64-apple-ios/release/libdala_beam_ios.a"
SIM_ARM64_LIB="$SCRIPT_DIR/rust/target/aarch64-apple-ios-sim/release/libdala_beam_ios.a"
SIM_X86_64_LIB="$SCRIPT_DIR/rust/target/x86_64-apple-ios/release/libdala_beam_ios.a"
UNIVERSAL_SIM_LIB="$SCRIPT_DIR/rust/target/universal-sim-libdala_beam_ios.a"

case "$ENV_NAME" in
    ios-device)
        copy_required "$DEVICE_LIB" "$SCRIPT_DIR/Frameworks/libdala_beam_ios_device.a" "device library"
        ;;
    ios-simulator)
        case "$ARCH_VALUE" in
            auto)
                case "$(uname -m)" in
                    arm64|aarch64) ARCH_VALUE="arm64" ;;
                    x86_64|amd64) ARCH_VALUE="x86_64" ;;
                    *) die "Unsupported host arch '$(uname -m)'; pass --arch" ;;
                esac
                ;;
        esac
        case "$ARCH_VALUE" in
            arm64)
                copy_required "$SIM_ARM64_LIB" "$SCRIPT_DIR/Frameworks/libdala_beam_ios_simulator.a" "arm64 simulator library"
                ;;
            x86_64)
                copy_required "$SIM_X86_64_LIB" "$SCRIPT_DIR/Frameworks/libdala_beam_ios_simulator.a" "x86_64 simulator library"
                ;;
            universal)
                if [[ ! -f "$UNIVERSAL_SIM_LIB" ]]; then
                    [[ -f "$SIM_ARM64_LIB" && -f "$SIM_X86_64_LIB" ]] || die "Missing simulator libraries for universal lipo"
                    lipo -create "$SIM_ARM64_LIB" "$SIM_X86_64_LIB" -output "$UNIVERSAL_SIM_LIB"
                fi
                copy_required "$UNIVERSAL_SIM_LIB" "$SCRIPT_DIR/Frameworks/libdala_beam_ios_simulator.a" "universal simulator library"
                ;;
            *) die "Unsupported simulator arch '$ARCH_VALUE'" ;;
        esac
        ;;
    "")
        copy_required "$DEVICE_LIB" "$SCRIPT_DIR/Frameworks/libdala_beam_ios_device.a" "device library"
        [[ -f "$SIM_ARM64_LIB" && -f "$SIM_X86_64_LIB" ]] || die "Missing simulator libraries for default build"
        lipo -create "$SIM_ARM64_LIB" "$SIM_X86_64_LIB" -output "$UNIVERSAL_SIM_LIB"
        copy_required "$UNIVERSAL_SIM_LIB" "$SCRIPT_DIR/Frameworks/libdala_beam_ios_simulator.a" "universal simulator library"
        ;;
    *)
        die "Unsupported env '$ENV_NAME'"
        ;;
esac

echo ""
echo "=== Build complete ==="
echo "Libraries are in: $SCRIPT_DIR/Frameworks/"

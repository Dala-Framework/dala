#!/bin/bash
# Xcode build phase script - build/copy Dala Rust static libraries.
# Runs before compilation.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -z "$SCRIPT_DIR" ] || [ ! -d "$SCRIPT_DIR" ]; then
    SCRIPT_DIR="${SRCROOT}/ios"
fi

die() {
    echo "Error: $*" >&2
    exit 1
}

echo "=== dala Rust Build Phase ==="
echo "Project dir: $SCRIPT_DIR"

command -v cargo >/dev/null 2>&1 || die "Rust is not installed. Please install from https://rustup.rs"
command -v rustup >/dev/null 2>&1 || die "rustup is not installed. Please install from https://rustup.rs"

PLATFORM_NAME="${PLATFORM_NAME:-}"
ARCHS_VALUE="${ARCHS:-${CURRENT_ARCH:-}}"

resolve_env() {
    case "$PLATFORM_NAME" in
        iphoneos) echo "ios-device" ;;
        iphonesimulator) echo "ios-simulator" ;;
        "")
            # Manual invocation outside Xcode: preserve old behavior by building all.
            echo ""
            ;;
        *)
            die "Unsupported PLATFORM_NAME '$PLATFORM_NAME'. Expected iphoneos or iphonesimulator."
            ;;
    esac
}

resolve_arch() {
    local env_name="$1"
    [[ -n "$env_name" ]] || { echo ""; return; }
    if [[ "$env_name" == "ios-device" ]]; then
        echo "arm64"
        return
    fi

    local has_arm64=0 has_x86_64=0
    for arch in $ARCHS_VALUE; do
        case "$arch" in
            arm64) has_arm64=1 ;;
            x86_64) has_x86_64=1 ;;
            "") ;;
            *) die "Unsupported simulator architecture '$arch' (ARCHS='$ARCHS_VALUE')" ;;
        esac
    done

    if [[ $has_arm64 -eq 1 && $has_x86_64 -eq 1 ]]; then
        echo "universal"
    elif [[ $has_x86_64 -eq 1 ]]; then
        echo "x86_64"
    elif [[ $has_arm64 -eq 1 ]]; then
        echo "arm64"
    else
        case "$(uname -m)" in
            arm64|aarch64) echo "arm64" ;;
            x86_64|amd64) echo "x86_64" ;;
            *) die "Cannot determine simulator architecture; set ARCHS or DALA_IOS_SIM_ARCH" ;;
        esac
    fi
}

ENV_NAME="$(resolve_env)"
ARCH_VALUE="$(resolve_arch "$ENV_NAME")"

BUILD_ARGS=()
if [[ -n "$ENV_NAME" ]]; then
    BUILD_ARGS+=(--env "$ENV_NAME")
    BUILD_ARGS+=(--arch "$ARCH_VALUE")
fi

echo "Building Rust libraries (env=${ENV_NAME:-all(default)} arch=${ARCH_VALUE:-all})..."
"$SCRIPT_DIR/rust/build_ios.sh" "${BUILD_ARGS[@]}"

copy_required() {
    local src="$1"
    local dst="$2"
    local label="$3"
    [[ -f "$src" ]] || die "Missing $label: $src"
    cp "$src" "$dst"
    echo "✓ Copied $label"
}

mkdir -p "$SCRIPT_DIR/Frameworks"

DEVICE_LIB="$SCRIPT_DIR/rust/target/aarch64-apple-ios/release/libdala_beam_ios.a"
SIM_ARM64_LIB="$SCRIPT_DIR/rust/target/aarch64-apple-ios-sim/release/libdala_beam_ios.a"
SIM_X86_64_LIB="$SCRIPT_DIR/rust/target/x86_64-apple-ios/release/libdala_beam_ios.a"
UNIVERSAL_SIM_LIB="$SCRIPT_DIR/rust/target/universal-sim-libdala_beam_ios.a"

if [[ "$ENV_NAME" == "ios-device" ]]; then
    copy_required "$DEVICE_LIB" "$SCRIPT_DIR/Frameworks/libdala_beam_ios_device.a" "device library"
elif [[ "$ENV_NAME" == "ios-simulator" ]]; then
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
        *)
            die "Unsupported resolved simulator arch '$ARCH_VALUE'"
            ;;
    esac
else
    # No selector / manual invocation: preserve previous behavior (device + universal sim).
    copy_required "$DEVICE_LIB" "$SCRIPT_DIR/Frameworks/libdala_beam_ios_device.a" "device library"
    if [[ -f "$SIM_ARM64_LIB" && -f "$SIM_X86_64_LIB" ]]; then
        lipo -create "$SIM_ARM64_LIB" "$SIM_X86_64_LIB" -output "$UNIVERSAL_SIM_LIB"
        copy_required "$UNIVERSAL_SIM_LIB" "$SCRIPT_DIR/Frameworks/libdala_beam_ios_simulator.a" "universal simulator library"
    else
        die "Missing simulator libraries for default build (expected arm64 and x86_64 simulator outputs)"
    fi
fi

echo "=== Rust build complete ==="
echo "Libraries are in: $SCRIPT_DIR/Frameworks/"

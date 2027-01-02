#!/bin/bash
# build_android.sh - Build Dala Rust static libraries for Android.
#
# Usage:
#   ./build_android.sh [--env android-emulator|android-device]
#                      [--abi <abi>[,<abi>...]] [--features <f>] [--release]
#
# Defaults:
#   No selector builds all supported Android ABIs (backward compatible).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUST_DIR="$SCRIPT_DIR"

usage() {
    cat <<'USAGE'
Usage: build_android.sh [options]

Options:
  --env <android-emulator|android-device>
                           Canonical build environment.
  --abi <abi[,abi...]>     Android ABI(s) to build. Repeatable.
                           Supported: arm64-v8a, armeabi-v7a, x86_64, x86
  --features <features>    Cargo features to pass through.
  --release                Accepted for compatibility (release is default).
  --help                   Show this help.

Defaults:
  No selector builds all supported ABIs.
  android-device defaults to: arm64-v8a,armeabi-v7a
  android-emulator defaults to host arch (arm64-v8a on arm64, x86_64 on x86_64).

Environment:
  DALA_BUILD_ENV       Fallback for --env.
  DALA_ANDROID_ABIS    Fallback for --abi (comma/space separated).
  ANDROID_NDK_HOME     Preferred NDK path.
  ANDROID_NDK_ROOT     Alternate NDK path.
  ANDROID_HOME/ANDROID_SDK_ROOT
                       SDK root used for NDK discovery.
  DALA_ANDROID_MAX_PAGE_SIZE
                       ELF max-page-size (default: 16384).
USAGE
}

die() {
    echo "Error: $*" >&2
    exit 1
}

warn() {
    echo "Warning: $*" >&2
}

ENV_NAME="${DALA_BUILD_ENV:-}"
ABI_CSV="${DALA_ANDROID_ABIS:-}"
FEATURES=""
EXPLICIT_SELECTOR=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --env)
            [[ $# -ge 2 ]] || die "--env requires a value"
            ENV_NAME="$2"
            EXPLICIT_SELECTOR=1
            shift 2
            ;;
        --abi)
            [[ $# -ge 2 ]] || die "--abi requires a value"
            if [[ -n "$ABI_CSV" ]]; then
                ABI_CSV="$ABI_CSV,$2"
            else
                ABI_CSV="$2"
            fi
            EXPLICIT_SELECTOR=1
            shift 2
            ;;
        --features)
            [[ $# -ge 2 ]] || die "--features requires a value"
            FEATURES="$2"
            shift 2
            ;;
        --release)
            # Compatibility no-op: release is the default profile.
            shift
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

normalize_abi() {
    case "$1" in
        arm64-v8a|armeabi-v7a|x86_64|x86) echo "$1" ;;
        *) die "Unsupported Android ABI '$1'. Supported: arm64-v8a, armeabi-v7a, x86_64, x86" ;;
    esac
}

rust_target_for_abi() {
    case "$1" in
        arm64-v8a) echo "aarch64-linux-android" ;;
        armeabi-v7a) echo "armv7-linux-androideabi" ;;
        x86_64) echo "x86_64-linux-android" ;;
        x86) echo "i686-linux-android" ;;
        *) die "Unsupported Android ABI '$1'" ;;
    esac
}

ndk_clang_prefix() {
    case "$1" in
        armv7-linux-androideabi) echo "armv7a-linux-androideabi" ;;
        *) echo "$1" ;;
    esac
}

host_default_abi() {
    case "$(uname -m)" in
        arm64|aarch64) echo "arm64-v8a" ;;
        x86_64|amd64) echo "x86_64" ;;
        *) echo "x86_64" ;;
    esac
}

validate_env() {
    case "$1" in
        ""|android-emulator|android-device) ;;
        *) die "Unsupported environment '$1'. Supported selectors: android-emulator, android-device" ;;
    esac
}

validate_env "$ENV_NAME"

SELECTED_ABIS=()
if [[ -n "$ABI_CSV" ]]; then
    IFS=',' read -r -a _abi_parts <<< "$ABI_CSV"
    for part in "${_abi_parts[@]}"; do
        # also allow space-separated inside an element
        for abi in $part; do
            [[ -n "$abi" ]] || continue
            SELECTED_ABIS+=("$(normalize_abi "$abi")")
        done
    done
elif [[ "$ENV_NAME" == "android-device" ]]; then
    SELECTED_ABIS=("arm64-v8a" "armeabi-v7a")
elif [[ "$ENV_NAME" == "android-emulator" ]]; then
    SELECTED_ABIS=("$(host_default_abi)")
else
    # Backward-compatible default: all supported ABIs.
    SELECTED_ABIS=("arm64-v8a" "armv7-linux-androideabi" "x86_64" "x86")
    # Fix: use actual ABI names in default list.
    SELECTED_ABIS=("arm64-v8a" "armeabi-v7a" "x86_64" "x86")
fi

[[ ${#SELECTED_ABIS[@]} -gt 0 ]] || die "No Android ABIs selected"

# De-dupe while preserving order.
DEDUPED_ABIS=()
for abi in "${SELECTED_ABIS[@]}"; do
    seen=0
    for existing in "${DEDUPED_ABIS[@]:-}"; do
        if [[ "$existing" == "$abi" ]]; then seen=1; break; fi
    done
    [[ $seen -eq 1 ]] || DEDUPED_ABIS+=("$abi")
done
SELECTED_ABIS=("${DEDUPED_ABIS[@]}")

is_usable_ndk() {
    local ndk_dir="$1"
    [[ -d "$ndk_dir/toolchains/llvm/prebuilt" ]] || return 1
    local host_dir
    for host_dir in "$ndk_dir"/toolchains/llvm/prebuilt/*; do
        [[ -d "$host_dir/bin" ]] || continue
        # usable if any clang linker exists
        if ls "$host_dir"/bin/*-clang >/dev/null 2>&1; then
            return 0
        fi
    done
    return 1
}

discover_ndk() {
    local candidates=()
    local searched=()

    if [[ -n "${ANDROID_NDK_HOME:-}" ]]; then
        candidates+=("$ANDROID_NDK_HOME")
        searched+=("ANDROID_NDK_HOME=$ANDROID_NDK_HOME")
    fi
    if [[ -n "${ANDROID_NDK_ROOT:-}" ]]; then
        candidates+=("$ANDROID_NDK_ROOT")
        searched+=("ANDROID_NDK_ROOT=$ANDROID_NDK_ROOT")
    fi

    local sdk_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
    if [[ -n "$sdk_root" && -d "$sdk_root/ndk" ]]; then
        searched+=("SDK_NDK_DIR=$sdk_root/ndk")
        # Prefer the historically tested version when present, then newest-first.
        if [[ -d "$sdk_root/ndk/27.0.12077973" ]]; then
            candidates+=("$sdk_root/ndk/27.0.12077973")
        fi
        while IFS= read -r dir; do
            candidates+=("$dir")
        done < <(ls -1d "$sdk_root"/ndk/* 2>/dev/null | sort -V -r)
    elif [[ -n "$sdk_root" ]]; then
        searched+=("SDK_NDK_DIR=$sdk_root/ndk (missing)")
    else
        searched+=("ANDROID_HOME/ANDROID_SDK_ROOT (unset)")
    fi

    local ndk
    for ndk in "${candidates[@]:-}"; do
        [[ -n "$ndk" ]] || continue
        if is_usable_ndk "$ndk"; then
            echo "$ndk"
            return 0
        fi
    done

    echo "Error: No usable Android NDK found." >&2
    echo "Searched: ${searched[*]:-none}" >&2
    echo "Provide a usable NDK via ANDROID_NDK_HOME/ANDROID_NDK_ROOT or install one under ANDROID_HOME/ndk/." >&2
    return 1
}

resolve_ndk_host() {
    local ndk_dir="$1"
    local preferred=""
    case "$(uname -s | tr '[:upper:]' '[:lower:]')" in
        darwin) preferred="darwin-x86_64" ;;
        linux) preferred="linux-x86_64" ;;
        *) die "Unsupported host OS '$(uname -s)'" ;;
    esac

    if [[ -d "$ndk_dir/toolchains/llvm/prebuilt/$preferred/bin" ]]; then
        echo "$preferred"
        return 0
    fi

    local host_dir
    for host_dir in "$ndk_dir"/toolchains/llvm/prebuilt/*; do
        [[ -d "$host_dir/bin" ]] || continue
        if ls "$host_dir"/bin/*-clang >/dev/null 2>&1; then
            basename "$host_dir"
            return 0
        fi
    done

    die "No usable NDK host toolchain found under $ndk_dir/toolchains/llvm/prebuilt (expected $preferred or another host with *-clang binaries)"
}

ndk_linker() {
    local ndk_dir="$1"
    local ndk_host="$2"
    local target="$3"
    local prefix
    prefix="$(ndk_clang_prefix "$target")"
    local bin_dir="$ndk_dir/toolchains/llvm/prebuilt/$ndk_host/bin"
    local exact="$bin_dir/${prefix}-clang"
    if [[ -f "$exact" ]]; then
        echo "$exact"
        return 0
    fi

    local found
    found=$( (ls "$bin_dir/${prefix}"*-clang 2>/dev/null || true) | grep -E "/${prefix}[0-9]+-clang$" | sort | tail -n 1)
    if [[ -n "$found" ]]; then
        echo "$found"
        return 0
    fi

    echo "Error: Android NDK linker not found for ABI target ${target} (prefix ${prefix})." >&2
    echo "  Looked in: $bin_dir" >&2
    echo "  NDK: $ndk_dir" >&2
    echo "Fix: install a complete Android NDK or set ANDROID_NDK_HOME/ANDROID_NDK_ROOT to a valid NDK." >&2
    return 1
}

ANDROID_NDK="$(discover_ndk)"
NDK_HOST="$(resolve_ndk_host "$ANDROID_NDK")"

echo "Using Android NDK: $ANDROID_NDK"
echo "Detected NDK host: $NDK_HOST"
echo "Selected ABIs: ${SELECTED_ABIS[*]}"

# Install targets if not present
for abi in "${SELECTED_ABIS[@]}"; do
    target="$(rust_target_for_abi "$abi")"
    if ! rustup target list --installed | grep -q "^${target}$"; then
        echo "Installing Rust target: $target"
        rustup target add "$target"
    fi
done

# 16 KB ELF page alignment (required for Android 15+ / Google Play 16 KB check).
# Keep explicit so builds are reproducible without ambient RUSTFLAGS.
: "${DALA_ANDROID_MAX_PAGE_SIZE:=16384}"
RUSTFLAGS="${RUSTFLAGS:+$RUSTFLAGS }-C link-arg=-Wl,-z,max-page-size=${DALA_ANDROID_MAX_PAGE_SIZE} -C link-arg=-Wl,-z,common-page-size=${DALA_ANDROID_MAX_PAGE_SIZE}"
export RUSTFLAGS

for abi in "${SELECTED_ABIS[@]}"; do
    target="$(rust_target_for_abi "$abi")"
    echo "Building for ABI $abi (target $target)..."

    TARGET_UPPER=$(echo "$target" | tr '[:lower:]-' '[:upper:]_')
    TARGET_LINKER="$(ndk_linker "$ANDROID_NDK" "$NDK_HOST" "$target")"
    export "CARGO_TARGET_${TARGET_UPPER}_LINKER=$TARGET_LINKER"

    cd "$RUST_DIR"
    if [[ -n "$FEATURES" ]]; then
        cargo build --target "$target" --release --features "$FEATURES"
    else
        cargo build --target "$target" --release
    fi

    echo "Built: $RUST_DIR/target/$target/release/libdala_beam.a"
done

echo ""
echo "Android build complete!"
echo "ABIs: ${SELECTED_ABIS[*]}"
echo "Libraries are in: $RUST_DIR/target/*/release/"

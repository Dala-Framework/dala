#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
assert_contains() {
  local haystack="$1" needle="$2" msg="$3"
  grep -Fq -- "$needle" <<<"$haystack" || fail "$msg (missing: $needle)"
}
assert_not_contains() {
  local haystack="$1" needle="$2" msg="$3"
  if grep -Fq -- "$needle" <<<"$haystack"; then
    fail "$msg (unexpected: $needle)"
  fi
}

make_fake_bin() {
  local bindir="$TMP/bin"
  mkdir -p "$bindir"

  cat > "$bindir/rustup" <<'SH'
#!/bin/bash
set -euo pipefail
if [[ "${1:-}" == "target" && "${2:-}" == "list" && "${3:-}" == "--installed" ]]; then
  if [[ -n "${FAKE_RUSTUP_INSTALLED:-}" ]]; then
    printf '%s\n' $FAKE_RUSTUP_INSTALLED
  fi
  exit 0
fi
if [[ "${1:-}" == "target" && "${2:-}" == "add" ]]; then
  echo "rustup target add $3" >> "${FAKE_LOG:?}"
  exit 0
fi
echo "unexpected rustup args: $*" >&2
exit 1
SH
  chmod +x "$bindir/rustup"

  cat > "$bindir/cargo" <<'SH'
#!/bin/bash
set -euo pipefail
echo "cargo $*" >> "${FAKE_LOG:?}"
target=""; manifest=""; prev=""
for arg in "$@"; do
  if [[ "$prev" == "--target" ]]; then target="$arg"; prev=""; continue; fi
  if [[ "$prev" == "--manifest-path" ]]; then manifest="$arg"; prev=""; continue; fi
  case "$arg" in
    --target) prev="--target" ;;
    --manifest-path) prev="--manifest-path" ;;
  esac
done
[[ -n "$target" ]] || { echo "fake cargo: missing --target" >&2; exit 1; }
crate="dala_beam_ios"
if [[ "$manifest" == *"native/dala_nif/Cargo.toml" ]]; then crate="dala_nif"; fi
mkdir -p "target/$target/release" "$PWD/target/$target/release"
: > "target/$target/release/lib${crate}.a"
: > "$PWD/target/$target/release/lib${crate}.a"
if [[ "$crate" == "dala_nif" ]]; then
  mkdir -p "$PWD/native/dala_nif/target/$target/release"
  : > "$PWD/native/dala_nif/target/$target/release/libdala_nif.a"
fi
exit 0
SH
  chmod +x "$bindir/cargo"

  cat > "$bindir/lipo" <<'SH'
#!/bin/bash
set -euo pipefail
echo "lipo $*" >> "${FAKE_LOG:?}"
out=""; prev=""
for arg in "$@"; do
  if [[ "$prev" == "-output" ]]; then out="$arg"; prev=""; continue; fi
  if [[ "$arg" == "-output" ]]; then prev="-output"; fi
done
[[ -n "$out" ]] || { echo "fake lipo missing -output" >&2; exit 1; }
mkdir -p "$(dirname "$out")"
: > "$out"
exit 0
SH
  chmod +x "$bindir/lipo"
  echo "$bindir"
}

echo "== ios build_ios.sh tests =="
BINDIR="$(make_fake_bin)"
export PATH="$BINDIR:$PATH"
export FAKE_RUSTUP_INSTALLED="aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios"

FAKE_LOG="$TMP/ios_default.log"; export FAKE_LOG; : > "$FAKE_LOG"
(cd "$ROOT" && bash ios/rust/build_ios.sh) >"$TMP/ios_default.out" 2>&1 || { cat "$TMP/ios_default.out"; fail "ios default failed"; }
log="$(cat "$FAKE_LOG")"; out="$(cat "$TMP/ios_default.out")"
assert_contains "$log" "--target aarch64-apple-ios" "ios default builds device target"
assert_contains "$log" "--target aarch64-apple-ios-sim" "ios default builds arm64 sim target"
assert_contains "$log" "--target x86_64-apple-ios" "ios default builds x86_64 sim target"
assert_contains "$log" "lipo -create" "ios default creates universal"
assert_contains "$out" "universal simulator library" "ios default reports universal"

FAKE_LOG="$TMP/ios_sim_arm64.log"; : > "$FAKE_LOG"
(cd "$ROOT" && bash ios/rust/build_ios.sh --env ios-simulator --arch arm64) >"$TMP/ios_sim_arm64.out" 2>&1 || { cat "$TMP/ios_sim_arm64.out"; fail "ios sim arm64 failed"; }
log="$(cat "$FAKE_LOG")"
assert_contains "$log" "--target aarch64-apple-ios-sim" "ios sim arm64 builds arm64 sim"
assert_not_contains "$log" "--target aarch64-apple-ios " "ios sim arm64 should not build device"
assert_not_contains "$log" "--target x86_64-apple-ios" "ios sim arm64 should not build x86_64"
assert_not_contains "$log" "lipo -create" "ios sim arm64 no universal"

FAKE_LOG="$TMP/ios_sim_x64.log"; : > "$FAKE_LOG"
(cd "$ROOT" && bash ios/rust/build_ios.sh --env ios-simulator --arch x86_64) >"$TMP/ios_sim_x64.out" 2>&1 || { cat "$TMP/ios_sim_x64.out"; fail "ios sim x64 failed"; }
log="$(cat "$FAKE_LOG")"
assert_contains "$log" "--target x86_64-apple-ios" "ios sim x64 builds x86_64"
assert_not_contains "$log" "--target aarch64-apple-ios-sim" "ios sim x64 should not build arm64 sim"
assert_not_contains "$log" "lipo -create" "ios sim x64 no universal"

FAKE_LOG="$TMP/ios_device.log"; : > "$FAKE_LOG"
(cd "$ROOT" && bash ios/rust/build_ios.sh --env ios-device) >"$TMP/ios_device.out" 2>&1 || { cat "$TMP/ios_device.out"; fail "ios device failed"; }
log="$(cat "$FAKE_LOG")"
assert_contains "$log" "--target aarch64-apple-ios" "ios device builds device target"
assert_not_contains "$log" "--target aarch64-apple-ios-sim" "ios device should not build sim"
assert_not_contains "$log" "--target x86_64-apple-ios" "ios device should not build x86_64 sim"
assert_not_contains "$log" "lipo -create" "ios device no universal"

FAKE_LOG="$TMP/ios_universal.log"; : > "$FAKE_LOG"
(cd "$ROOT" && bash ios/rust/build_ios.sh --env ios-simulator --arch universal) >"$TMP/ios_universal.out" 2>&1 || { cat "$TMP/ios_universal.out"; fail "ios universal failed"; }
log="$(cat "$FAKE_LOG")"
assert_contains "$log" "--target aarch64-apple-ios-sim" "ios universal builds arm64 sim"
assert_contains "$log" "--target x86_64-apple-ios" "ios universal builds x86_64 sim"
assert_contains "$log" "lipo -create" "ios universal creates lipo"

if (cd "$ROOT" && bash ios/rust/build_ios.sh --env ios-nope) >"$TMP/ios_bad.out" 2>&1; then fail "ios invalid env should fail"; fi
assert_contains "$(cat "$TMP/ios_bad.out")" "Unsupported environment" "ios invalid env message"

echo "== android build_android.sh tests =="
NDK="$TMP/sdk/ndk/26.1.10909125"
mkdir -p "$NDK/toolchains/llvm/prebuilt/darwin-x86_64/bin"
for name in aarch64-linux-android28-clang armv7a-linux-androideabi28-clang x86_64-linux-android28-clang i686-linux-android28-clang; do
  : > "$NDK/toolchains/llvm/prebuilt/darwin-x86_64/bin/$name"
  chmod +x "$NDK/toolchains/llvm/prebuilt/darwin-x86_64/bin/$name"
done
export ANDROID_HOME="$TMP/sdk"
unset ANDROID_NDK_HOME ANDROID_NDK_ROOT
export FAKE_RUSTUP_INSTALLED="aarch64-linux-android armv7-linux-androideabi x86_64-linux-android i686-linux-android"

FAKE_LOG="$TMP/android_default.log"; : > "$FAKE_LOG"
(cd "$ROOT" && bash android/jni/rust/build_android.sh) >"$TMP/android_default.out" 2>&1 || { cat "$TMP/android_default.out"; fail "android default failed"; }
log="$(cat "$FAKE_LOG")"; out="$(cat "$TMP/android_default.out")"
assert_contains "$log" "--target aarch64-linux-android" "android default builds arm64"
assert_contains "$log" "--target armv7-linux-androideabi" "android default builds arm32"
assert_contains "$log" "--target x86_64-linux-android" "android default builds x86_64"
assert_contains "$log" "--target i686-linux-android" "android default builds x86"
assert_contains "$out" "26.1.10909125" "android discovers NDK from SDK (non-hardcoded version)"

FAKE_LOG="$TMP/android_emu_x64.log"; : > "$FAKE_LOG"
(cd "$ROOT" && bash android/jni/rust/build_android.sh --env android-emulator --abi x86_64) >"$TMP/android_emu_x64.out" 2>&1 || { cat "$TMP/android_emu_x64.out"; fail "android emulator x86_64 failed"; }
log="$(cat "$FAKE_LOG")"
assert_contains "$log" "--target x86_64-linux-android" "android emulator x86_64 builds x86_64"
assert_not_contains "$log" "--target aarch64-linux-android" "android emulator x86_64 should not build arm64"
assert_not_contains "$log" "--target armv7-linux-androideabi" "android emulator x86_64 should not build arm32"

FAKE_LOG="$TMP/android_device.log"; : > "$FAKE_LOG"
(cd "$ROOT" && bash android/jni/rust/build_android.sh --env android-device) >"$TMP/android_device.out" 2>&1 || { cat "$TMP/android_device.out"; fail "android device failed"; }
log="$(cat "$FAKE_LOG")"
assert_contains "$log" "--target aarch64-linux-android" "android device builds arm64"
assert_contains "$log" "--target armv7-linux-androideabi" "android device builds arm32"
assert_not_contains "$log" "--target x86_64-linux-android" "android device should not build x86_64"

if (cd "$ROOT" && bash android/jni/rust/build_android.sh --nope) >"$TMP/android_badopt.out" 2>&1; then fail "android unknown option should fail"; fi
assert_contains "$(cat "$TMP/android_badopt.out")" "Unknown option" "android unknown option message"
if (cd "$ROOT" && bash android/jni/rust/build_android.sh --abi mips) >"$TMP/android_badabi.out" 2>&1; then fail "android unknown abi should fail"; fi
assert_contains "$(cat "$TMP/android_badabi.out")" "Unsupported Android ABI" "android unknown abi message"

rm -f "$NDK/toolchains/llvm/prebuilt/darwin-x86_64/bin/x86_64-linux-android28-clang"
FAKE_LOG="$TMP/android_missing_linker.log"; : > "$FAKE_LOG"
if (cd "$ROOT" && bash android/jni/rust/build_android.sh --abi x86_64) >"$TMP/android_missing_linker.out" 2>&1; then fail "android missing linker should fail"; fi
assert_contains "$(cat "$TMP/android_missing_linker.out")" "x86_64" "android missing linker names target/abi context"

echo "ALL TESTS PASSED"

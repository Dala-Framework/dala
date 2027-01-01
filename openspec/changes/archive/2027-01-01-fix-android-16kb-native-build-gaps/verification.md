# Verification notes

## 3.1 ELF alignment (Dala-produced Android .so)

Built `native/dala_nif` (cdylib, produces `libdala_nif.so`) for `aarch64-linux-android` with NDK 27.0.12077973 and no ambient `RUSTFLAGS` (relies on repo `.cargo/config.toml` target rustflags).

Command:

```sh
CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER=$HOME/Library/Android/sdk/ndk/27.0.12077973/toolchains/llvm/prebuilt/darwin-x86_64/bin/aarch64-linux-android35-clang \
  cargo build --manifest-path native/dala_nif/Cargo.toml --target aarch64-linux-android --release
```

Inspection:

```sh
$HOME/Library/Android/sdk/ndk/27.0.12077973/toolchains/llvm/prebuilt/darwin-x86_64/bin/llvm-readelf -l target/aarch64-linux-android/release/libdala_nif.so | grep LOAD
```

Output (LOAD segments):

```text
  LOAD           0x000000 0x0000000000000000 0x0000000000000000 0x03c290 0x03c290 R   0x4000
  LOAD           0x03c290 0x0000000000040290 0x0000000000040290 0x09a3b0 0x09a3b0 R E 0x4000
  LOAD           0x0d6640 0x00000000000de640 0x00000000000de640 0x005b20 0x0069c0 RW  0x4000
  LOAD           0x0dc160 0x00000000000e8160 0x00000000000e8160 0x001948 0x0022e8 RW  0x4000
```

Result: all LOAD segments aligned to `0x4000` (16 KB).

Also verified:
- `bash -n android/jni/rust/build_android.sh` (syntax OK)
- `.cargo/config.toml` TOML parse + both 16KB link-arg values for all 4 Android targets in `android/jni/rust`, `native/dala_nif`, `native/dala_onnx`, `native/dala_gpu`.

## 3.2 Reported-libs ownership (out of scope for this repo)

| Library | Ownership | Evidence |
|---|---|---|
| `libinet_gethost.so` | OTP runtime (inet) | OTP binary packaged in OTP runtime tarballs; not in this repo (`rg libinet_gethost` no source/build ownership). Built/released via dala_dev + OTP runtime pipeline (`otp-runtime-distribution` spec). |
| `liberl_child_setup.so` | OTP runtime (erts) | OTP binary; same ownership as above. |
| `libepmd.so` | OTP runtime (epmd) | OTP binary; same ownership as above. |
| `libsurface_util_jni.so` | AndroidX CameraX | Third-party dependency binary. |
| `libimage_processing_util_jni.so` | AndroidX CameraX | Third-party dependency binary. |
| `libbarhopper_v3.so` | ML Kit | Third-party dependency binary. |
| `libhello2.so` | Consumer app (uses Dala) | Not found in this repo source (`rg "hello2" android native ios lib` = no matches); confirmed by user as app using Dala, not a Dala repo artifact. |

No repo-owned source produces these .so names.

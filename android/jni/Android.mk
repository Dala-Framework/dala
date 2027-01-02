# Android.mk for integrating Rust libraries (legacy/reference path).
# Canonical Android integration is the CMake template in dala_new
# (priv/templates/dala.new/android/app/src/main/jni/CMakeLists.txt.eex),
# which builds/links the Rust staticlibs into the app JNI shared library.
#
# This file is kept for manual/legacy ndk-build workflows.
# NOTE: Rust cargo target dirs use Rust triples (aarch64-linux-android,
# armv7-linux-androideabi), not Android ABI names (arm64-v8a, armeabi-v7a).
# Canonical Gradle/CMake builds use ${DALA_DIR}/target/${RUST_TARGET}/release/
# for both libdala_nif.a and libdala_beam.a.
# 16 KB ELF alignment is required for Android 15+ page-size compatibility and
# is exported to consumers so the final linked shared library is aligned.

LOCAL_PATH := $(call my-dir)

# ============================================================================
# Rust library (dala_beam) - staticlib produced by Cargo
# Legacy ndk-build path: android/jni/rust/target/<rust-triple>/release/
# ============================================================================
include $(CLEAR_VARS)

LOCAL_MODULE := dala_beam_rust
# Legacy path: this uses Android ABI naming; actual Rust output dirs use triples.
# Prefer the canonical CMake template for real builds.
LOCAL_SRC_FILES := rust/target/$(TARGET_ARCH_ABI)/release/libdala_beam.a

# Ensure Rust is built before this module
LOCAL_ADDITIONAL_DEPENDENCIES := \
    $(LOCAL_PATH)/rust/target/$(TARGET_ARCH_ABI)/release/libdala_beam.a

LOCAL_EXPORT_C_INCLUDES := $(LOCAL_PATH)
LOCAL_EXPORT_LDLIBS := -llog
# 16 KB ELF page alignment for final linked shared libraries (Android 15+).
LOCAL_EXPORT_LDFLAGS := -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384

include $(PREBUILT_STATIC_LIBRARY)

# ============================================================================
# Build Rust before NDK build
# ============================================================================
$(LOCAL_PATH)/rust/target/%/release/libdala_beam.a:
	cd $(LOCAL_PATH)/rust && ./build_android.sh

# Android.mk for integrating Rust libraries (legacy/reference path).
# Canonical Android integration is the CMake template in dala_new
# (priv/templates/dala.new/android/app/src/main/jni/CMakeLists.txt.eex),
# which builds/links the Rust staticlibs into the app JNI shared library.
#
# This file is kept for manual/legacy ndk-build workflows. If you use it,
# ensure the final linked shared library uses 16 KB ELF alignment:
#   LOCAL_LDFLAGS += -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384
# (required for Android 15+ 16 KB page-size compatibility).

LOCAL_PATH := $(call my-dir)

# ============================================================================
# Rust library (dala_beam) - staticlib produced by Cargo
# ============================================================================
include $(CLEAR_VARS)

LOCAL_MODULE := dala_beam_rust
LOCAL_SRC_FILES := rust/target/$(TARGET_ARCH_ABI)/release/libdala_beam.a

# Ensure Rust is built before this module
LOCAL_ADDITIONAL_DEPENDENCIES := \
    $(LOCAL_PATH)/rust/target/$(TARGET_ARCH_ABI)/release/libdala_beam.a

LOCAL_EXPORT_C_INCLUDES := $(LOCAL_PATH)
LOCAL_EXPORT_LDLIBS := -llog

include $(PREBUILT_STATIC_LIBRARY)

# ============================================================================
# Build Rust before NDK build
# ============================================================================
$(LOCAL_PATH)/rust/target/%/release/libdala_beam.a:
	cd $(LOCAL_PATH)/rust && ./build_android.sh

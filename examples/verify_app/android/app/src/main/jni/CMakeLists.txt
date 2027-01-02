cmake_minimum_required(VERSION 3.22.1)
project(verifyapp)

# Paths injected by build.gradle (read from android/local.properties or env vars).
# OTP_RELEASE (arm64), OTP_RELEASE_ARM32, OTP_RELEASE_X86_64, OTP_RELEASE_X86,
# ERTS_VSN, DALA_DIR are set via -D flags.

# Select OTP path and Rust target based on target ABI.
if(ANDROID_ABI STREQUAL "arm64-v8a")
    set(OTP_DIR "${OTP_RELEASE}")
    set(RUST_TARGET "aarch64-linux-android")
    set(RUST_TARGET_ENV "AARCH64_LINUX_ANDROID")
    set(RUST_LINKER_CLANG "aarch64-linux-android28-clang")
elseif(ANDROID_ABI STREQUAL "armeabi-v7a")
    set(OTP_DIR "${OTP_RELEASE_ARM32}")
    set(RUST_TARGET "armv7-linux-androideabi")
    set(RUST_TARGET_ENV "ARMV7_LINUX_ANDROIDEABI")
    set(RUST_LINKER_CLANG "armv7a-linux-androideabi28-clang")
elseif(ANDROID_ABI STREQUAL "x86_64")
    set(OTP_DIR "${OTP_RELEASE_X86_64}")
    set(RUST_TARGET "x86_64-linux-android")
    set(RUST_TARGET_ENV "X86_64_LINUX_ANDROID")
    set(RUST_LINKER_CLANG "x86_64-linux-android28-clang")
elseif(ANDROID_ABI STREQUAL "x86")
    set(OTP_DIR "${OTP_RELEASE_X86}")
    set(RUST_TARGET "i686-linux-android")
    set(RUST_TARGET_ENV "I686_LINUX_ANDROID")
    set(RUST_LINKER_CLANG "i686-linux-android28-clang")
else()
    message(FATAL_ERROR
        "Dala Android build: unsupported ABI '${ANDROID_ABI}'.\n"
        "  Supported: arm64-v8a, armeabi-v7a, x86_64, x86\n"
        "Fix: set DALA_ANDROID_ABIS/dala.android_abis to a supported ABI.")
endif()

if(NOT OTP_DIR OR OTP_DIR STREQUAL "")
    message(FATAL_ERROR
        "Dala Android build: OTP runtime path is not set for ABI ${ANDROID_ABI}.\n"
        "  arm64-v8a  -> OTP_RELEASE / DALA_ANDROID_OTP_RELEASE\n"
        "  armeabi-v7a -> OTP_RELEASE_ARM32 / DALA_ANDROID_OTP_RELEASE_ARM32\n"
        "  x86_64     -> OTP_RELEASE_X86_64 / DALA_ANDROID_OTP_RELEASE_X86_64\n"
        "  x86        -> OTP_RELEASE_X86 / DALA_ANDROID_OTP_RELEASE_X86\n"
        "Fix: configure the matching OTP runtime path for the selected ABI.")
endif()

# ── Rust native bridge (BEAM launcher + NIFs) ─────────────────────────────
# Cross-compile the Rust static libs for the current ABI at CMake configure
# time, then link them into the JNI shared library below.

# NDK host prebuilt discovery (supports non-hardcoded host dirs).
set(_DALA_NDK_PREBUILT_ROOT "${CMAKE_ANDROID_NDK}/toolchains/llvm/prebuilt")
set(_DALA_NDK_HOST_CANDIDATES "")
if(CMAKE_HOST_APPLE)
    list(APPEND _DALA_NDK_HOST_CANDIDATES "darwin-x86_64")
elseif(CMAKE_HOST_WIN32)
    list(APPEND _DALA_NDK_HOST_CANDIDATES "windows-x86_64")
else()
    list(APPEND _DALA_NDK_HOST_CANDIDATES "linux-x86_64")
endif()
if(EXISTS "${_DALA_NDK_PREBUILT_ROOT}")
    file(GLOB _DALA_NDK_HOST_DIRS LIST_DIRECTORIES true "${_DALA_NDK_PREBUILT_ROOT}/*")
    foreach(_host_dir ${_DALA_NDK_HOST_DIRS})
        if(IS_DIRECTORY "${_host_dir}/bin")
            get_filename_component(_host_name "${_host_dir}" NAME)
            list(APPEND _DALA_NDK_HOST_CANDIDATES "${_host_name}")
        endif()
    endforeach()
endif()
list(REMOVE_DUPLICATES _DALA_NDK_HOST_CANDIDATES)

set(NDK_BIN_DIR "")
set(RUST_LINKER "")
foreach(_host ${_DALA_NDK_HOST_CANDIDATES})
    set(_bin_dir "${_DALA_NDK_PREBUILT_ROOT}/${_host}/bin")
    set(_linker "${_bin_dir}/${RUST_LINKER_CLANG}")
    if(EXISTS "${_linker}")
        set(NDK_BIN_DIR "${_bin_dir}")
        set(RUST_LINKER "${_linker}")
        break()
    endif()
endforeach()

find_program(CARGO_EXECUTABLE cargo HINTS "$ENV{HOME}/.cargo/bin")
if(NOT CARGO_EXECUTABLE)
    message(FATAL_ERROR
        "Dala Android build: cargo not found. Install Rust (https://rustup.rs) and ensure cargo is on PATH.\n"
        "  ABI: ${ANDROID_ABI}\n"
        "  Searched: PATH and $ENV{HOME}/.cargo/bin")
endif()

if(NOT EXISTS "${RUST_LINKER}")
    message(FATAL_ERROR
        "Dala Android build: Android NDK linker not found for ABI ${ANDROID_ABI}.\n"
        "  Expected linker name: ${RUST_LINKER_CLANG}\n"
        "  Searched NDK prebuilt root: ${_DALA_NDK_PREBUILT_ROOT}\n"
        "  Candidate hosts: ${_DALA_NDK_HOST_CANDIDATES}\n"
        "  NDK: ${CMAKE_ANDROID_NDK}\n"
        "Fix: install Android NDK (via Android SDK Manager) and ensure CMAKE_ANDROID_NDK is set by Gradle.")
endif()

# Keep Rust outputs in one explicit target dir so expected paths are stable.
set(DALA_CARGO_TARGET_DIR "${DALA_DIR}/target")
# 16 KB ELF page alignment (required for Android 15+ / Google Play 16 KB check).
set(DALA_RUSTFLAGS "-C link-arg=-Wl,-z,max-page-size=16384 -C link-arg=-Wl,-z,common-page-size=16384")

set(DALA_NIF_LIB "${DALA_CARGO_TARGET_DIR}/${RUST_TARGET}/release/libdala_nif.a")
set(DALA_BEAM_LIB "${DALA_CARGO_TARGET_DIR}/${RUST_TARGET}/release/libdala_beam.a")

execute_process(
    COMMAND ${CMAKE_COMMAND} -E env
        "CARGO_TARGET_DIR=${DALA_CARGO_TARGET_DIR}"
        "CARGO_TARGET_${RUST_TARGET_ENV}_LINKER=${RUST_LINKER}"
        "RUSTFLAGS=${DALA_RUSTFLAGS}"
        "${CARGO_EXECUTABLE}" build --manifest-path "${DALA_DIR}/native/dala_nif/Cargo.toml" --target "${RUST_TARGET}" --release --lib
    WORKING_DIRECTORY "${DALA_DIR}"
    RESULT_VARIABLE DALA_NIF_BUILD_RESULT
    OUTPUT_VARIABLE DALA_NIF_BUILD_OUT
    ERROR_VARIABLE DALA_NIF_BUILD_ERR
)
if(NOT DALA_NIF_BUILD_RESULT EQUAL 0)
    message(FATAL_ERROR
        "Dala Android build: failed to build dala_nif for ${RUST_TARGET} (ABI ${ANDROID_ABI}).\n"
        "  cargo: ${CARGO_EXECUTABLE}\n"
        "  manifest: ${DALA_DIR}/native/dala_nif/Cargo.toml\n"
        "  linker: ${RUST_LINKER}\n"
        "  target dir: ${DALA_CARGO_TARGET_DIR}\n"
        "Fix: install the Rust Android target with `rustup target add ${RUST_TARGET}` and verify Android NDK/OpenJDK setup.\n"
        "---- cargo stdout ----\n${DALA_NIF_BUILD_OUT}\n"
        "---- cargo stderr ----\n${DALA_NIF_BUILD_ERR}")
endif()
if(NOT EXISTS "${DALA_NIF_LIB}")
    message(FATAL_ERROR
        "Dala Android build: cargo reported success but libdala_nif.a was not produced.\n"
        "  Expected: ${DALA_NIF_LIB}\n"
        "  ABI: ${ANDROID_ABI}\n"
        "  target: ${RUST_TARGET}\n"
        "  cargo: ${CARGO_EXECUTABLE}\n"
        "  target dir: ${DALA_CARGO_TARGET_DIR}\n"
        "Fix: ensure `rustup target add ${RUST_TARGET}` is installed and re-run the build; confirm DALA_DIR points to the Dala dependency.\n"
        "---- cargo stdout ----\n${DALA_NIF_BUILD_OUT}\n"
        "---- cargo stderr ----\n${DALA_NIF_BUILD_ERR}")
endif()

execute_process(
    COMMAND ${CMAKE_COMMAND} -E env
        "CARGO_TARGET_DIR=${DALA_CARGO_TARGET_DIR}"
        "CARGO_TARGET_${RUST_TARGET_ENV}_LINKER=${RUST_LINKER}"
        "RUSTFLAGS=${DALA_RUSTFLAGS}"
        "${CARGO_EXECUTABLE}" build --manifest-path "${DALA_DIR}/android/jni/rust/Cargo.toml" --target "${RUST_TARGET}" --release
    WORKING_DIRECTORY "${DALA_DIR}"
    RESULT_VARIABLE DALA_BEAM_BUILD_RESULT
    OUTPUT_VARIABLE DALA_BEAM_BUILD_OUT
    ERROR_VARIABLE DALA_BEAM_BUILD_ERR
)
if(NOT DALA_BEAM_BUILD_RESULT EQUAL 0)
    message(FATAL_ERROR
        "Dala Android build: failed to build dala_beam for ${RUST_TARGET} (ABI ${ANDROID_ABI}).\n"
        "  cargo: ${CARGO_EXECUTABLE}\n"
        "  manifest: ${DALA_DIR}/android/jni/rust/Cargo.toml\n"
        "  linker: ${RUST_LINKER}\n"
        "  target dir: ${DALA_CARGO_TARGET_DIR}\n"
        "Fix: install the Rust Android target with `rustup target add ${RUST_TARGET}` and verify Android NDK/OpenJDK setup.\n"
        "---- cargo stdout ----\n${DALA_BEAM_BUILD_OUT}\n"
        "---- cargo stderr ----\n${DALA_BEAM_BUILD_ERR}")
endif()
if(NOT EXISTS "${DALA_BEAM_LIB}")
    message(FATAL_ERROR
        "Dala Android build: cargo reported success but libdala_beam.a was not produced.\n"
        "  Expected: ${DALA_BEAM_LIB}\n"
        "  ABI: ${ANDROID_ABI}\n"
        "  target: ${RUST_TARGET}\n"
        "  cargo: ${CARGO_EXECUTABLE}\n"
        "  target dir: ${DALA_CARGO_TARGET_DIR}\n"
        "Fix: ensure `rustup target add ${RUST_TARGET}` is installed and re-run the build; confirm DALA_DIR points to the Dala dependency.\n"
        "---- cargo stdout ----\n${DALA_BEAM_BUILD_OUT}\n"
        "---- cargo stderr ----\n${DALA_BEAM_BUILD_ERR}")
endif()

add_library(verifyapp SHARED
    beam_jni.c
)

# Android 16KB page size compatibility (required for Android 15+ devices).
target_link_options(verifyapp PRIVATE
    "-Wl,-z,max-page-size=16384"
    "-Wl,-z,common-page-size=16384"
)

target_include_directories(verifyapp PRIVATE
    ${DALA_DIR}/android/jni
    ${OTP_DIR}/${ERTS_VSN}/include
)

target_compile_definitions(verifyapp PRIVATE STATIC_ERLANG_NIF)

target_link_libraries(verifyapp
    PRIVATE
    -Wl,--allow-multiple-definition
    -Wl,--whole-archive
    ${DALA_BEAM_LIB}
    ${DALA_NIF_LIB}
    ${OTP_DIR}/${ERTS_VSN}/lib/libbeam.a
    ${OTP_DIR}/${ERTS_VSN}/lib/internal/liberts_internal_r.a
    ${OTP_DIR}/${ERTS_VSN}/lib/internal/libethread.a
    ${OTP_DIR}/${ERTS_VSN}/lib/libzstd.a
    ${OTP_DIR}/${ERTS_VSN}/lib/libepcre.a
    ${OTP_DIR}/${ERTS_VSN}/lib/libryu.a
    ${OTP_DIR}/${ERTS_VSN}/lib/asn1rt_nif.a
    -Wl,--no-whole-archive
    android
    log
    z
    m
    dl
    c++_static
)

use rustler::{Binary, Encoder, Env, NifResult, Term};
use std::sync::Mutex;

#[cfg(target_os = "android")]
mod android;
mod background;
mod callbacks;
mod common;
mod ffi;
#[cfg(target_os = "ios")]
mod ios;
mod nifs;
mod onnx;
mod protocol;
mod protocol_generated;
mod tree;

use common::*;
use protocol::*;
use tree::*;

// Global tree for patch-based rendering
lazy_static::lazy_static! {
    static ref TREE: Mutex<Tree> = Mutex::new(Tree::new());
    // Serializes full-tree/patch application end to end. Never acquired by
    // native event callbacks, so event dispatch cannot deadlock with renders.
    static ref RENDER_LOCK: Mutex<()> = Mutex::new(());
}

// ============================================================================
// Helpers
// ============================================================================

pub(crate) fn atom<'a>(env: Env<'a>, name: &str) -> Term<'a> {
    rustler::types::atom::Atom::from_str(env, name)
        .unwrap()
        .to_term(env)
}

pub(crate) fn ok<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok(atom(env, "ok"))
}

pub(crate) fn term_or_error<'a>(env: Env<'a>, opt: Option<Term<'a>>) -> NifResult<Term<'a>> {
    match opt {
        Some(t) => Ok(t),
        None => Ok((atom(env, "error"), "operation failed").encode(env)),
    }
}

fn error_tuple<'a>(env: Env<'a>, message: &str) -> Term<'a> {
    (atom(env, "error"), message.to_string()).encode(env)
}

fn term_to_string(term: Term) -> NifResult<String> {
    match term.decode::<String>() {
        Ok(s) => Ok(s),
        Err(_) => term.atom_to_string(),
    }
}

#[cfg(target_os = "ios")]
fn c_string(ptr: *const libc::c_char) -> String {
    if ptr.is_null() {
        return String::new();
    }

    unsafe { std::ffi::CStr::from_ptr(ptr) }
        .to_string_lossy()
        .into_owned()
}

// Register Bluetooth callbacks with Objective-C code.
#[cfg(target_os = "ios")]
pub(crate) fn register_bluetooth_callbacks() {
    unsafe extern "C" fn device_found_callback(
        identifier: *const libc::c_char,
        name: *const libc::c_char,
        rssi: libc::c_int,
        advertisement_data: *const libc::c_char,
    ) {
        callbacks::deliver(callbacks::CallbackMessage::BluetoothDeviceFound {
            identifier: c_string(identifier),
            name: c_string(name),
            rssi: rssi as i32,
            advertisement: callbacks::parse_json_or_null(&c_string(advertisement_data)),
        });
    }

    unsafe extern "C" fn device_connected_callback(identifier: *const libc::c_char) {
        callbacks::deliver(callbacks::CallbackMessage::BluetoothConnected(c_string(
            identifier,
        )));
    }

    unsafe extern "C" fn device_connect_failed_callback(
        identifier: *const libc::c_char,
        error: *const libc::c_char,
    ) {
        callbacks::deliver(callbacks::CallbackMessage::BluetoothConnectFailed {
            identifier: c_string(identifier),
            error: c_string(error),
        });
    }

    unsafe extern "C" fn device_disconnected_callback(identifier: *const libc::c_char) {
        callbacks::deliver(callbacks::CallbackMessage::BluetoothDisconnected(c_string(
            identifier,
        )));
    }

    unsafe extern "C" fn state_changed_callback(state: *const libc::c_char) {
        callbacks::deliver(callbacks::CallbackMessage::BluetoothStateChanged(c_string(
            state,
        )));
    }

    unsafe extern "C" fn services_discovered_callback(
        identifier: *const libc::c_char,
        services_json: *const libc::c_char,
        error: *const libc::c_char,
    ) {
        let id = c_string(identifier);
        let err = c_string(error);
        if !err.is_empty() {
            callbacks::deliver(callbacks::CallbackMessage::BluetoothOperationError {
                identifier: id,
                operation: "discover_services".to_string(),
                error: err,
            });
            return;
        }
        let services = callbacks::parse_json_or_null(&c_string(services_json));
        callbacks::deliver(callbacks::CallbackMessage::BluetoothServicesDiscovered {
            identifier: id,
            services,
        });
    }

    unsafe extern "C" fn characteristic_read_callback(
        identifier: *const libc::c_char,
        service: *const libc::c_char,
        characteristic: *const libc::c_char,
        value: *const u8,
        value_len: libc::size_t,
        error: *const libc::c_char,
    ) {
        let id = c_string(identifier);
        let svc = c_string(service);
        let chr = c_string(characteristic);
        let err = c_string(error);
        if !err.is_empty() {
            callbacks::deliver(callbacks::CallbackMessage::BluetoothOperationError {
                identifier: id,
                operation: "read_characteristic".to_string(),
                error: err,
            });
            return;
        }
        let bytes = if value.is_null() || value_len == 0 {
            Vec::new()
        } else {
            std::slice::from_raw_parts(value, value_len).to_vec()
        };
        callbacks::deliver(callbacks::CallbackMessage::BluetoothCharacteristicRead {
            identifier: id,
            service_uuid: svc,
            characteristic_uuid: chr,
            value: bytes,
        });
    }

    unsafe extern "C" fn characteristic_written_callback(
        identifier: *const libc::c_char,
        service: *const libc::c_char,
        characteristic: *const libc::c_char,
        error: *const libc::c_char,
    ) {
        let id = c_string(identifier);
        let svc = c_string(service);
        let chr = c_string(characteristic);
        let err = c_string(error);
        if !err.is_empty() {
            callbacks::deliver(callbacks::CallbackMessage::BluetoothOperationError {
                identifier: id,
                operation: "write_characteristic".to_string(),
                error: err,
            });
            return;
        }
        callbacks::deliver(callbacks::CallbackMessage::BluetoothCharacteristicWritten {
            identifier: id,
            service_uuid: svc,
            characteristic_uuid: chr,
        });
    }

    unsafe extern "C" fn characteristic_notified_callback(
        identifier: *const libc::c_char,
        service: *const libc::c_char,
        characteristic: *const libc::c_char,
        value: *const u8,
        value_len: libc::size_t,
    ) {
        let bytes = if value.is_null() || value_len == 0 {
            Vec::new()
        } else {
            std::slice::from_raw_parts(value, value_len).to_vec()
        };
        callbacks::deliver(callbacks::CallbackMessage::BluetoothNotificationReceived {
            identifier: c_string(identifier),
            service_uuid: c_string(service),
            characteristic_uuid: c_string(characteristic),
            value: bytes,
        });
    }

    // Register callbacks with Objective-C
    extern "C" {
        fn DalaBluetoothSetDeviceFoundCallback(
            callback: unsafe extern "C" fn(
                *const libc::c_char,
                *const libc::c_char,
                libc::c_int,
                *const libc::c_char,
            ),
        );
        fn DalaBluetoothSetDeviceConnectedCallback(
            callback: unsafe extern "C" fn(*const libc::c_char),
        );
        fn DalaBluetoothSetDeviceConnectFailedCallback(
            callback: unsafe extern "C" fn(*const libc::c_char, *const libc::c_char),
        );
        fn DalaBluetoothSetDeviceDisconnectedCallback(
            callback: unsafe extern "C" fn(*const libc::c_char),
        );
        fn DalaBluetoothSetStateChangedCallback(
            callback: unsafe extern "C" fn(*const libc::c_char),
        );
        fn DalaBluetoothSetServicesDiscoveredCallback(
            callback: unsafe extern "C" fn(*const libc::c_char, *const libc::c_char, *const libc::c_char),
        );
        fn DalaBluetoothSetCharacteristicReadCallback(
            callback: unsafe extern "C" fn(
                *const libc::c_char,
                *const libc::c_char,
                *const libc::c_char,
                *const u8,
                libc::size_t,
                *const libc::c_char,
            ),
        );
        fn DalaBluetoothSetCharacteristicWrittenCallback(
            callback: unsafe extern "C" fn(
                *const libc::c_char,
                *const libc::c_char,
                *const libc::c_char,
                *const libc::c_char,
            ),
        );
        fn DalaBluetoothSetCharacteristicNotifiedCallback(
            callback: unsafe extern "C" fn(
                *const libc::c_char,
                *const libc::c_char,
                *const libc::c_char,
                *const u8,
                libc::size_t,
            ),
        );
    }

    unsafe {
        DalaBluetoothSetDeviceFoundCallback(device_found_callback);
        DalaBluetoothSetDeviceConnectedCallback(device_connected_callback);
        DalaBluetoothSetDeviceConnectFailedCallback(device_connect_failed_callback);
        DalaBluetoothSetDeviceDisconnectedCallback(device_disconnected_callback);
        DalaBluetoothSetStateChangedCallback(state_changed_callback);
        DalaBluetoothSetServicesDiscoveredCallback(services_discovered_callback);
        DalaBluetoothSetCharacteristicReadCallback(characteristic_read_callback);
        DalaBluetoothSetCharacteristicWrittenCallback(characteristic_written_callback);
        DalaBluetoothSetCharacteristicNotifiedCallback(characteristic_notified_callback);
    }
}

#[cfg(not(target_os = "ios"))]
#[allow(dead_code)]
pub(crate) fn register_bluetooth_callbacks() {
    // No-op on non-iOS platforms
}

// ============================================================================
// Platform
// ============================================================================

#[rustler::nif]
fn platform<'a>(env: Env<'a>) -> Term<'a> {
    #[cfg(target_os = "ios")]
    return atom(env, "ios");

    #[cfg(target_os = "android")]
    return atom(env, "android");

    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    return atom(env, "unknown");
}

// ============================================================================
// Logging
// ============================================================================

#[rustler::nif]
fn log<'a>(env: Env<'a>, msg: Term<'a>) -> NifResult<Term<'a>> {
    let msg_str: String = msg.decode()?;
    platform_log(&msg_str);
    ok(env)
}

#[rustler::nif]
fn log_level<'a>(env: Env<'a>, level: Term<'a>, msg: Term<'a>) -> NifResult<Term<'a>> {
    let level_str: String = term_to_string(level)?;
    let msg_str: String = term_to_string(msg)?;
    platform_log_with_level(&level_str, &msg_str);
    ok(env)
}

// ============================================================================
// UI / Rendering
// ============================================================================

#[rustler::nif]
fn set_transition<'a>(env: Env<'a>, transition: Term<'a>) -> NifResult<Term<'a>> {
    let s: String = term_to_string(transition)?;
    set_transition_internal(&s);
    ok(env)
}

fn set_root_transactional<F>(bytes: &[u8], transition: &str, platform: F) -> Result<(), String>
where
    F: FnOnce(&[u8], &str) -> Result<(), String>,
{
    let _render_guard = RENDER_LOCK
        .lock()
        .map_err(|_| "render lock poisoned".to_string())?;

    let decoded_tree = decode_full_tree(bytes).map_err(|err| err.to_string())?;

    let current_generation = TREE
        .lock()
        .map_err(|_| "tree lock poisoned".to_string())?
        .generation;

    if decoded_tree.generation <= current_generation {
        return Err(format!(
            "stale render generation {} (current {})",
            decoded_tree.generation, current_generation
        ));
    }

    platform(bytes, transition)?;

    let mut tree = TREE.lock().map_err(|_| "tree lock poisoned".to_string())?;
    *tree = decoded_tree;
    Ok(())
}

#[rustler::nif(schedule = "DirtyCpu")]
fn set_root_binary<'a>(env: Env<'a>, binary: Binary<'a>) -> NifResult<Term<'a>> {
    let bytes = binary.as_slice();
    let transition = get_transition_and_clear();

    match set_root_transactional(bytes, &transition, platform_set_root_binary) {
        Ok(()) => ok(env),
        Err(reason) => Ok(error_tuple(env, &reason)),
    }
}

#[rustler::nif]
fn set_event_dispatcher<'a>(env: Env<'a>, pid: Term<'a>) -> NifResult<Term<'a>> {
    let pid: rustler::types::LocalPid = pid.decode()?;
    set_event_dispatcher_internal(pid);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn exit_app<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    platform_exit_app();
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn safe_area<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let insets = platform_safe_area();
    Ok((insets.top, insets.right, insets.bottom, insets.left).encode(env))
}

// ============================================================================
// Incremental rendering (patch-based)
// ============================================================================

fn apply_patches_transactional<F>(bytes: &[u8], platform: F) -> Result<(), String>
where
    F: FnOnce(&[u8]) -> Result<(), String>,
{
    let _render_guard = RENDER_LOCK
        .lock()
        .map_err(|_| "render lock poisoned".to_string())?;

    let snapshot = TREE
        .lock()
        .map_err(|_| "tree lock poisoned".to_string())?
        .clone();

    let staged_tree = decode_and_apply(&snapshot, bytes).map_err(|err| err.to_string())?;
    platform(bytes)?;

    let mut tree = TREE.lock().map_err(|_| "tree lock poisoned".to_string())?;
    *tree = staged_tree;
    Ok(())
}

#[rustler::nif(schedule = "DirtyCpu")]
fn apply_patches<'a>(env: Env<'a>, binary: Binary<'a>) -> NifResult<Term<'a>> {
    let bytes = binary.as_slice();

    match apply_patches_transactional(bytes, platform_apply_patches) {
        Ok(()) => ok(env),
        Err(reason) => Ok(error_tuple(env, &reason)),
    }
}

// ============================================================================
// Device APIs — Haptic / Clipboard / Share
// ============================================================================

#[rustler::nif(schedule = "DirtyCpu")]
fn haptic<'a>(env: Env<'a>, _type: Term<'a>) -> NifResult<Term<'a>> {
    let _t: String = _type.decode()?;
    platform_haptic(&_t);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn clipboard_put<'a>(env: Env<'a>, text: Term<'a>) -> NifResult<Term<'a>> {
    let s: String = text.decode()?;
    platform_clipboard_put(&s);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn clipboard_get<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    match platform_clipboard_get(env) {
        Some(term) => Ok(term),
        None => Ok(atom(env, "empty")),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn share_text<'a>(env: Env<'a>, text: Term<'a>) -> NifResult<Term<'a>> {
    let s: String = text.decode()?;
    platform_share_text(&s);
    ok(env)
}

// ============================================================================
// Wakelock
// ============================================================================

#[rustler::nif(schedule = "DirtyCpu")]
fn wakelock_enable<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    #[cfg(target_os = "android")]
    {
        if let Some(mut jni_env) = crate::android::get_jni_env() {
            crate::common::platform_wakelock_enable_with_env(&mut jni_env);
            return ok(env);
        }
    }
    platform_wakelock_enable();
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn wakelock_disable<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    #[cfg(target_os = "android")]
    {
        if let Some(mut jni_env) = crate::android::get_jni_env() {
            crate::common::platform_wakelock_disable_with_env(&mut jni_env);
            return ok(env);
        }
    }
    platform_wakelock_disable();
    ok(env)
}

#[rustler::nif(name = "wakelock_enabled?", schedule = "DirtyCpu")]
fn wakelock_enabled<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    #[cfg(target_os = "android")]
    {
        if let Some(mut jni_env) = crate::android::get_jni_env() {
            let enabled = crate::common::platform_wakelock_enabled_with_env(&mut jni_env);
            return if enabled {
                Ok(atom(env, "true"))
            } else {
                Ok(atom(env, "false"))
            };
        }
    }
    let enabled = platform_wakelock_enabled();
    if enabled {
        Ok(atom(env, "true"))
    } else {
        Ok(atom(env, "false"))
    }
}

// ============================================================================
// Motion Sensors (Accelerometer / Gyroscope)
// ============================================================================

#[rustler::nif(schedule = "DirtyCpu")]
fn motion_available<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    #[cfg(target_os = "ios")]
    let available = ios::motion_available();
    #[cfg(target_os = "android")]
    let available = android::motion_available();
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    let available = crate::common::platform_motion_available();
    if available {
        Ok(atom(env, "true"))
    } else {
        Ok(atom(env, "false"))
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn motion_start<'a>(env: Env<'a>, sensors: Term<'a>, interval: Term<'a>) -> NifResult<Term<'a>> {
    let sensors_list: Vec<String> = sensors.decode()?;
    let interval_ms: u64 = interval.decode()?;
    #[cfg(target_os = "ios")]
    ios::motion_start(&sensors_list, interval_ms);
    #[cfg(target_os = "android")]
    android::motion_start(&sensors_list, interval_ms);
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    {
        let s = sensors_list.join(",");
        crate::common::platform_motion_start(&s, interval_ms);
    }
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn motion_stop<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    #[cfg(target_os = "ios")]
    ios::motion_stop();
    #[cfg(target_os = "android")]
    android::motion_stop();
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    crate::common::platform_motion_stop();
    ok(env)
}

// ============================================================================
// NFC
// ============================================================================

#[rustler::nif(schedule = "DirtyCpu")]
fn nfc_available<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    #[cfg(target_os = "ios")]
    let available = ios::nfc_available();
    #[cfg(target_os = "android")]
    let available = android::nfc_available();
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    let available = crate::common::platform_nfc_available();
    if available {
        Ok(atom(env, "true"))
    } else {
        Ok(atom(env, "false"))
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nfc_start_scan<'a>(env: Env<'a>, message: Term<'a>) -> NifResult<Term<'a>> {
    let msg: String = message.decode()?;
    #[cfg(target_os = "ios")]
    ios::nfc_start_scan(&msg);
    #[cfg(target_os = "android")]
    android::nfc_start_scan(&msg);
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    crate::common::platform_nfc_start_scan(&msg);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nfc_stop_scan<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    #[cfg(target_os = "ios")]
    ios::nfc_stop_scan();
    #[cfg(target_os = "android")]
    android::nfc_stop_scan();
    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    crate::common::platform_nfc_stop_scan();
    ok(env)
}

// ============================================================================
// CoreML (iOS only)
// ============================================================================

#[cfg(target_os = "ios")]
#[rustler::nif(schedule = "DirtyCpu")]
fn coreml_load_model<'a>(
    env: Env<'a>,
    model_path: String,
    identifier: String,
) -> NifResult<Term<'a>> {
    match ios::coreml_load_model(&model_path, &identifier) {
        Ok(()) => Ok(atom(env, "ok")),
        Err(e) => Ok((atom(env, "error"), e).encode(env)),
    }
}

#[cfg(not(target_os = "ios"))]
#[rustler::nif]
fn coreml_load_model<'a>(
    env: Env<'a>,
    _model_path: String,
    _identifier: String,
) -> NifResult<Term<'a>> {
    Ok(atom(env, "not_supported"))
}

#[cfg(target_os = "ios")]
#[rustler::nif(schedule = "DirtyCpu")]
fn coreml_unload_model<'a>(env: Env<'a>, identifier: String) -> NifResult<Term<'a>> {
    ios::coreml_unload_model(&identifier);
    ok(env)
}

#[cfg(not(target_os = "ios"))]
#[rustler::nif]
fn coreml_unload_model<'a>(env: Env<'a>, _identifier: String) -> NifResult<Term<'a>> {
    Ok(atom(env, "not_supported"))
}

#[cfg(target_os = "ios")]
#[rustler::nif(schedule = "DirtyCpu")]
fn coreml_is_model_loaded<'a>(env: Env<'a>, identifier: String) -> NifResult<Term<'a>> {
    if ios::coreml_is_model_loaded(&identifier) {
        Ok(atom(env, "true"))
    } else {
        Ok(atom(env, "false"))
    }
}

#[cfg(not(target_os = "ios"))]
#[rustler::nif]
fn coreml_is_model_loaded<'a>(env: Env<'a>, _identifier: String) -> NifResult<Term<'a>> {
    Ok(atom(env, "false"))
}

/// Global storage for CoreML prediction result (callback → NIF bridge)
#[cfg(target_os = "ios")]
static COREML_RESULT: Mutex<Option<(String, String)>> = Mutex::new(None);

/// C callback for CoreML predictions — stores result in global Mutex
#[cfg(target_os = "ios")]
unsafe extern "C" fn coreml_callback(
    _model_identifier: *const libc::c_char,
    result_json: *const libc::c_char,
    error: *const libc::c_char,
) {
    let mut guard = COREML_RESULT.lock().unwrap();
    if !error.is_null() {
        let err = std::ffi::CStr::from_ptr(error)
            .to_string_lossy()
            .to_string();
        *guard = Some((String::new(), err));
    } else if !result_json.is_null() {
        let result = std::ffi::CStr::from_ptr(result_json)
            .to_string_lossy()
            .to_string();
        *guard = Some((result, String::new()));
    }
}

#[cfg(target_os = "ios")]
#[rustler::nif(schedule = "DirtyCpu")]
fn coreml_predict<'a>(
    env: Env<'a>,
    identifier: String,
    inputs_json: String,
) -> NifResult<Term<'a>> {
    // Clear previous result
    *COREML_RESULT.lock().unwrap() = None;

    ios::coreml_predict(&identifier, &inputs_json, coreml_callback);

    // Retrieve result
    let guard = COREML_RESULT.lock().unwrap();
    match guard.as_ref() {
        Some((result, _)) if !result.is_empty() => {
            Ok((atom(env, "ok"), result.clone()).encode(env))
        }
        Some((_, err)) if !err.is_empty() => Ok((atom(env, "error"), err.clone()).encode(env)),
        _ => Ok((atom(env, "error"), "CoreML prediction returned no result").encode(env)),
    }
}

#[cfg(not(target_os = "ios"))]
#[rustler::nif]
fn coreml_predict<'a>(
    env: Env<'a>,
    _identifier: String,
    _inputs_json: String,
) -> NifResult<Term<'a>> {
    Ok(atom(env, "not_supported"))
}

#[cfg(target_os = "ios")]
#[rustler::nif(schedule = "DirtyCpu")]
fn coreml_loaded_models<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let models = ios::coreml_loaded_models();
    Ok(models.encode(env))
}

#[cfg(not(target_os = "ios"))]
#[rustler::nif]
fn coreml_loaded_models<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok(Vec::<String>::new().encode(env))
}

// ============================================================================
// ONNX Runtime (cross-platform)
// ============================================================================

#[rustler::nif(schedule = "DirtyCpu")]
fn onnx_create_session<'a>(env: Env<'a>, model_data: Binary<'a>) -> NifResult<Term<'a>> {
    let id = onnx::create_session(model_data.as_slice());
    if id == 0 {
        Ok((atom(env, "error"), "Failed to create ONNX session").encode(env))
    } else {
        Ok((atom(env, "ok"), id).encode(env))
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn onnx_destroy_session<'a>(env: Env<'a>, session_id: u64) -> NifResult<Term<'a>> {
    match onnx::destroy_session(session_id) {
        0 => ok(env),
        _ => Ok((atom(env, "error"), "Session not found").encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn onnx_run<'a>(env: Env<'a>, session_id: u64, input_data: Binary<'a>) -> NifResult<Term<'a>> {
    match onnx::run(session_id, input_data.as_slice()) {
        Some(output) => Ok((atom(env, "ok"), output).encode(env)),
        None => Ok((atom(env, "error"), "ONNX inference failed").encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn onnx_is_available<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    if onnx::is_available() {
        Ok(atom(env, "true"))
    } else {
        Ok(atom(env, "false"))
    }
}

#[rustler::nif]
fn onnx_session_count<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok(onnx::session_count().encode(env))
}

#[rustler::nif]
fn onnx_load_model_from_file<'a>(env: Env<'a>, path: String) -> NifResult<Term<'a>> {
    match std::fs::read(&path) {
        Ok(data) => {
            let id = onnx::create_session(&data);
            if id == 0 {
                Ok((
                    atom(env, "error"),
                    "Failed to create ONNX session from file",
                )
                    .encode(env))
            } else {
                Ok((atom(env, "ok"), id).encode(env))
            }
        }
        Err(e) => Ok((
            atom(env, "error"),
            format!("Failed to read model file: {}", e),
        )
            .encode(env)),
    }
}

// ============================================================================
// Locale / Language / Region
// ============================================================================

#[rustler::nif(schedule = "DirtyCpu")]
fn device_locale<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok(platform_device_locale(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn device_language<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok(platform_device_language(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn device_region<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok(platform_device_region(env))
}

// ============================================================================
// NIF initialization
// ============================================================================

#[cfg(test)]
mod protocol_edge_tests;

#[cfg(test)]
mod test_support {
    use std::sync::Mutex;

    lazy_static::lazy_static! {
        pub static ref TEST_RENDER_LOCK: Mutex<()> = Mutex::new(());
    }
}

#[cfg(test)]
mod render_lock_tests {
    use super::*;

    fn header(msg_type: u8, generation: u64) -> Vec<u8> {
        let mut bytes = vec![0xDA, 0xA1];
        bytes.extend_from_slice(&5u16.to_le_bytes());
        bytes.extend_from_slice(&0u16.to_le_bytes());
        bytes.push(msg_type);
        bytes.push(0);
        bytes.extend_from_slice(&generation.to_le_bytes());
        bytes.extend_from_slice(&0u32.to_le_bytes());
        bytes
    }

    fn empty_full_tree(generation: u64) -> Vec<u8> {
        header(1, generation)
    }

    fn empty_patch_frame(generation: u64) -> Vec<u8> {
        header(2, generation)
    }

    #[test]
    fn platform_dispatch_can_reenter_tree_lock_during_set_root() {
        let _guard = test_support::TEST_RENDER_LOCK.lock().unwrap();
        *TREE.lock().unwrap() = Tree::new();
        let bytes = empty_full_tree(1);
        let result = set_root_transactional(&bytes, "none", |_bytes, _transition| {
            match TREE.try_lock() {
                Ok(_guard) => Ok(()),
                Err(_) => Err("tree lock held during platform callback".to_string()),
            }
        });
        assert!(result.is_ok(), "{:?}", result);
    }

    #[test]
    fn platform_dispatch_can_reenter_tree_lock_during_apply_patches() {
        let _guard = test_support::TEST_RENDER_LOCK.lock().unwrap();
        *TREE.lock().unwrap() = Tree::new();
        let bytes = empty_patch_frame(2);
        let result = apply_patches_transactional(&bytes, |_bytes| match TREE.try_lock() {
            Ok(_guard) => Ok(()),
            Err(_) => Err("tree lock held during platform callback".to_string()),
        });
        assert!(result.is_ok(), "{:?}", result);
    }
}

rustler::init!("Elixir.Dala.Platform.Native");


#[cfg(test)]
mod render_tests {
    use super::*;

    fn header(msg_type: u8, generation: u64, count: u32) -> Vec<u8> {
        let mut bytes = vec![0xDA, 0xA1];
        bytes.extend_from_slice(&5u16.to_le_bytes());
        bytes.extend_from_slice(&0u16.to_le_bytes());
        bytes.push(msg_type);
        bytes.push(0);
        bytes.extend_from_slice(&generation.to_le_bytes());
        bytes.extend_from_slice(&count.to_le_bytes());
        bytes
    }

    fn empty_full_tree(generation: u64) -> Vec<u8> {
        header(1, generation, 0)
    }

    fn empty_patch_frame(generation: u64) -> Vec<u8> {
        header(2, generation, 0)
    }

    #[test]
    fn full_tree_generation_must_increase() {
        let _guard = test_support::TEST_RENDER_LOCK.lock().unwrap();
        let mut tree = TREE.lock().unwrap();
        *tree = Tree::new();
        drop(tree);

        set_root_transactional(&empty_full_tree(5), "none", |_, _| Ok(())).unwrap();
        let stale = set_root_transactional(&empty_full_tree(5), "none", |_, _| Ok(()));
        assert!(stale.unwrap_err().contains("stale render generation"));
        assert!(set_root_transactional(&empty_full_tree(4), "none", |_, _| Ok(())).is_err());
        assert!(set_root_transactional(&empty_full_tree(6), "none", |_, _| Ok(())).is_ok());
    }

    #[test]
    fn platform_failure_does_not_commit_tree() {
        let _guard = test_support::TEST_RENDER_LOCK.lock().unwrap();
        *TREE.lock().unwrap() = Tree::new();
        let tree = TREE.lock().unwrap();
        let before_generation = tree.generation;
        drop(tree);

        let result = set_root_transactional(&empty_full_tree(before_generation + 1), "none", |_, _| {
            Err("native rejected".to_string())
        });
        assert!(result.is_err());

        let tree = TREE.lock().unwrap();
        assert_eq!(tree.generation, before_generation);
        drop(tree);

        let result = apply_patches_transactional(&empty_patch_frame(before_generation + 1), |_| {
            Err("native rejected".to_string())
        });
        assert!(result.is_err());
        assert_eq!(TREE.lock().unwrap().generation, before_generation);
    }

    #[test]
    fn stale_patch_frame_is_rejected_without_commit() {
        let _guard = test_support::TEST_RENDER_LOCK.lock().unwrap();
        let generation = 10u64;
        TREE.lock().unwrap().generation = generation;

        let result = apply_patches_transactional(&empty_patch_frame(generation), |_| Ok(()));
        assert!(result.unwrap_err().contains("stale render generation"));

        assert!(apply_patches_transactional(&empty_patch_frame(generation + 1), |_| Ok(())).is_ok());
        assert_eq!(TREE.lock().unwrap().generation, generation + 1);
    }
}

// android.rs - Android-specific NIF implementations using JNI

use jni::objects::{JClass, JObject, JString, JValue};
use rustler::{Encoder, Env, Term};
use jni::JNIEnv;
use std::collections::HashMap;
use std::sync::{Arc, Mutex};

use crate::common::atom;

// Global storage for BluetoothGatt objects (device_id -> BluetoothGatt reference)
// This is needed because BLE operations require the BluetoothGatt object from the connection
lazy_static::lazy_static! {
    static ref GATT_CONNECTIONS: Arc<Mutex<HashMap<String, jni::objects::GlobalRef>>> =
        Arc::new(Mutex::new(HashMap::new()));
}

lazy_static::lazy_static! {
    static ref BRIDGE_CLASS: Mutex<String> = Mutex::new(
        std::env::var("DALA_BRIDGE_CLASS").unwrap_or_else(|_| "com/example/dala/DalaBridge".to_string())
    );
    static ref BRIDGE_CLASS_REF: Mutex<Option<jni::objects::GlobalRef>> = Mutex::new(None);
}

pub fn set_bridge_class(name: &str) {
    let mut g = BRIDGE_CLASS.lock().unwrap();
    *g = name.to_string();
}

/// Cache a global reference to the DalaBridge class while still on a Java
/// thread (JNI_OnLoad). Native threads attached later cannot resolve app
/// classes with FindClass because they lack the app class loader.
pub fn cache_bridge_class(env_raw: *mut std::ffi::c_void, name: &str) {
    unsafe {
        let mut env = match JNIEnv::from_raw(env_raw as *mut jni::sys::JNIEnv) {
            Ok(env) => env,
            Err(e) => {
                eprintln!("[Dala] cache_bridge_class: invalid env {:?}", e);
                return;
            }
        };
        match env.find_class(name) {
            Ok(cls) => match env.new_global_ref(&cls) {
                Ok(global) => {
                    *BRIDGE_CLASS_REF.lock().unwrap() = Some(global);
                }
                Err(e) => eprintln!("[Dala] Failed to create global ref for DalaBridge: {:?}", e),
            },
            Err(e) => eprintln!("[Dala] cache_bridge_class: find_class {} failed: {:?}", name, e),
        }
    }
}

// Helper: get the DalaBridge class
pub fn get_bridge_class<'a>(env: &mut JNIEnv<'a>) -> Option<JClass<'a>> {
    if let Some(global) = BRIDGE_CLASS_REF.lock().unwrap().as_ref() {
        if let Ok(obj) = env.new_local_ref(global.as_obj()) {
            return Some(JClass::from(obj));
        }
    }
    let name = BRIDGE_CLASS.lock().unwrap().clone();
    match env.find_class(&name) {
        Ok(c) => Some(c),
        Err(e) => {
            eprintln!("[Dala] Failed to find DalaBridge class {}: {:?}", name, e);
            // Fallback: try common generated package pattern by scanning known alt.
            let fallback = "com/example/dala/DalaBridge";
            if name != fallback {
                if let Ok(c) = env.find_class(fallback) {
                    return Some(c);
                }
            }
            None
        }
    }
}

// Helper: get JNIEnv from JavaVM (for functions that don't receive it directly)
pub fn get_jni_env() -> Option<JNIEnv<'static>> {
    // G_JVM is defined in dala-beam-android crate (android/jni/rust/src/lib.rs)
    // It's set during JNI_OnLoad
    extern "C" {
        #[link_name = "G_JVM"]
        static G_JVM: *mut std::ffi::c_void;
    }

    let raw_jvm = unsafe { G_JVM } as *mut jni::sys::JavaVM;
    let jvm = match unsafe { jni::JavaVM::from_raw(raw_jvm) } {
        Ok(jvm) => jvm,
        Err(e) => {
            eprintln!("[Dala] Invalid JavaVM pointer: {:?}", e);
            return None;
        }
    };
    let jvm: &'static jni::JavaVM = Box::leak(Box::new(jvm));
    match jvm.attach_current_thread_permanently() {
        Ok(env) => Some(env),
        Err(e) => {
            eprintln!("[Dala] Failed to attach thread: {:?}", e);
            None
        }
    }
}

// Helper: convert Rust string to Java string
fn to_jstring<'a>(env: &mut JNIEnv<'a>, s: &str) -> Option<JString<'a>> {
    match env.new_string(s) {
        Ok(jstr) => Some(jstr),
        Err(e) => {
            eprintln!("[Dala] Failed to create jstring: {:?}", e);
            None
        }
    }
}

// Helper: call a void method on DalaBridge
unsafe fn call_bridge_void<'a>(
    env: &mut JNIEnv<'a>,
    method: &str,
    sig: &str,
    args: &[jni::objects::JValue<'a, 'a>],
) {
    if let Some(class) = get_bridge_class(env) {
        let _ = env.call_static_method(class, method, sig, args);
    }
}

// ============================================================================
// Platform
// ============================================================================

#[allow(dead_code)]
pub fn platform() -> &'static str {
    "android"
}

// ============================================================================
// Logging
// ============================================================================

pub fn log(msg: &str) {
    // Use stderr which appears in logcat on Android
    eprintln!("[Dala] {}", msg);
}

pub fn log_with_level(level: &str, msg: &str) {
    let _full = format!("[{}] {}", level, msg);
    log(&_full);
}

// ============================================================================
// App lifecycle
// ============================================================================

pub fn set_root_binary(data: &[u8], transition: &str) -> Result<(), String> {
    unsafe {
        let mut jni_env = match get_jni_env() {
            Some(env) => env,
            None => return Err("android setRootFromBinary: failed to get JNIEnv".to_string()),
        };

        let class = match get_bridge_class(&mut jni_env) {
            Some(class) => class,
            None => return Err("android setRootFromBinary: DalaBridge class not found".to_string()),
        };

        let byte_array = match jni_env.new_byte_array(data.len() as i32) {
            Ok(arr) => arr,
            Err(e) => {
                return Err(format!(
                    "android setRootFromBinary: failed to allocate byte array: {:?}",
                    e
                ))
            }
        };
        let data_i8: Vec<i8> = data.iter().map(|&b| b as i8).collect();
        if let Err(e) = jni_env.set_byte_array_region(&byte_array, 0, &data_i8) {
            return Err(format!(
                "android setRootFromBinary: failed to copy bytes: {:?}",
                e
            ));
        }

        let jtransition = match jni_env.new_string(transition) {
            Ok(s) => s,
            Err(e) => {
                return Err(format!(
                    "android setRootFromBinary: failed to create transition string: {:?}",
                    e
                ))
            }
        };

        let j_byte_array = JObject::from(byte_array);
        let j_transition = JObject::from(jtransition);
        let args = [
            jni::objects::JValue::Object(&j_byte_array),
            jni::objects::JValue::Object(&j_transition),
        ];

        match jni_env.call_static_method(
            class,
            "setRootFromBinary",
            "([BLjava/lang/String;)Z",
            &args,
        ) {
            Ok(value) => {
                if value.z().unwrap_or(false) {
                    Ok(())
                } else {
                    Err("android setRootFromBinary returned false".to_string())
                }
            }
            Err(e) => Err(format!("android setRootFromBinary failed: {:?}", e)),
        }
    }
}

pub fn apply_patches(data: &[u8]) -> Result<(), String> {
    unsafe {
        let mut jni_env = match get_jni_env() {
            Some(env) => env,
            None => return Err("android applyPatches: failed to get JNIEnv".to_string()),
        };

        let class = match get_bridge_class(&mut jni_env) {
            Some(class) => class,
            None => return Err("android applyPatches: DalaBridge class not found".to_string()),
        };

        let byte_array = match jni_env.new_byte_array(data.len() as i32) {
            Ok(arr) => arr,
            Err(e) => {
                return Err(format!(
                    "android applyPatches: failed to allocate byte array: {:?}",
                    e
                ))
            }
        };
        let data_i8: Vec<i8> = data.iter().map(|&b| b as i8).collect();
        if let Err(e) = jni_env.set_byte_array_region(&byte_array, 0, &data_i8) {
            return Err(format!("android applyPatches: failed to copy bytes: {:?}", e));
        }

        let j_byte_array = JObject::from(byte_array);
        let args = [jni::objects::JValue::Object(&j_byte_array)];

        match jni_env.call_static_method(class, "applyPatches", "([B)Z", &args) {
            Ok(value) => {
                if value.z().unwrap_or(false) {
                    Ok(())
                } else {
                    Err("android applyPatches returned false".to_string())
                }
            }
            Err(e) => Err(format!("android applyPatches failed: {:?}", e)),
        }
    }
}

pub fn exit_app() {
    // Stub - requires JNIEnv from JavaVM
    eprintln!("[Dala] exit_app called (stub)");
}

// ============================================================================
// Safe area
// ============================================================================

pub fn safe_area() -> super::common::SafeArea {
    unsafe {
        if let Some(mut env) = get_jni_env() {
            if let Some(class) = get_bridge_class(&mut env) {
                if let Ok(val) = env.call_static_method(class, "getSafeArea", "()[F", &[]) {
                    if let Ok(obj) = val.l() {
                        if !obj.is_null() {
                            let jarr: jni::objects::JFloatArray = obj.into();
                            let mut out = [0.0f32; 4];
                            if env.get_float_array_region(&jarr, 0, &mut out).is_ok() {
                                return super::common::SafeArea {
                                    top: out[0] as f64,
                                    right: out[1] as f64,
                                    bottom: out[2] as f64,
                                    left: out[3] as f64,
                                };
                            }
                        }
                    }
                }
            }
        }
    }
    super::common::SafeArea {
        top: 0.0,
        bottom: 0.0,
        left: 0.0,
        right: 0.0,
    }
}

pub fn storage_dir(location: &str) -> Result<String, &'static str> {
    unsafe {
        let mut env = get_jni_env().ok_or("jni_unavailable")?;
        let class = get_bridge_class(&mut env).ok_or("bridge_not_found")?;
        let jloc = to_jstring(&mut env, location).ok_or("string_error")?;
        let j_obj = JObject::from(jloc);
        let val = env
            .call_static_method(
                class,
                "storage_dir",
                "(Ljava/lang/String;)Ljava/lang/String;",
                &[JValue::Object(&j_obj)],
            )
            .map_err(|_| "not_supported")?;
        let obj = val.l().map_err(|_| "not_supported")?;
        if obj.is_null() {
            return Err("not_supported");
        }
        let jstr: JString = obj.into();
        env.get_string(&jstr)
            .map(|s| s.to_string_lossy().to_string())
            .map_err(|_| "not_supported")
    }
}

pub fn storage_external_files_dir(location: &str) -> Result<String, &'static str> {
    unsafe {
        let mut env = get_jni_env().ok_or("jni_unavailable")?;
        let class = get_bridge_class(&mut env).ok_or("bridge_not_found")?;
        let jloc = to_jstring(&mut env, location).ok_or("string_error")?;
        let j_obj = JObject::from(jloc);
        let val = env
            .call_static_method(
                class,
                "storage_external_files_dir",
                "(Ljava/lang/String;)Ljava/lang/String;",
                &[JValue::Object(&j_obj)],
            )
            .map_err(|_| "not_supported")?;
        let obj = val.l().map_err(|_| "not_supported")?;
        if obj.is_null() {
            return Err("not_supported");
        }
        let jstr: JString = obj.into();
        env.get_string(&jstr)
            .map(|s| s.to_string_lossy().to_string())
            .map_err(|_| "not_supported")
    }
}

// ============================================================================
// UI Tree (test harness)
// ============================================================================

pub fn ui_tree<'a>(_env: rustler::Env<'a>) -> Option<rustler::Term<'a>> {
    // Stub - requires JNIEnv from JavaVM
    None
}

pub fn ui_debug<'a>(_env: rustler::Env<'a>) -> Option<rustler::Term<'a>> {
    // Stub - requires JNIEnv from JavaVM
    None
}

// ============================================================================
// Tap / Touch
// ============================================================================

pub fn tap_xy(_x: f64, _y: f64) {
    // Stub - requires JNIEnv from JavaVM
}

pub fn tap(_label: &str) {
    // Stub - requires JNIEnv from JavaVM
}

// ============================================================================
// Keyboard
// ============================================================================

pub fn type_text(_text: &str) {
    // Stub - requires JNIEnv from JavaVM
}

pub fn delete_backward() {
    // Stub - requires JNIEnv from JavaVM
}

pub fn clear_text() {
    // Stub - requires JNIEnv from JavaVM
}

pub fn long_press_xy(_x: f64, _y: f64, _ms: u64) {
    // Stub - requires JNIEnv from JavaVM
}

pub fn swipe_xy(_x1: f64, _y1: f64, _x2: f64, _y2: f64) {
    // Stub - requires JNIEnv from JavaVM
}

// ============================================================================
// Haptic
// ============================================================================

pub fn haptic(haptic_type: &str) {
    unsafe {
        if let Some(mut env) = get_jni_env() {
            if let Some(class) = get_bridge_class(&mut env) {
                if let Some(jstr) = to_jstring(&mut env, haptic_type) {
                    let j_obj = JObject::from(jstr);
                    let _ = env.call_static_method(
                        class,
                        "haptic",
                        "(Ljava/lang/String;)V",
                        &[JValue::Object(&j_obj)],
                    );
                }
            }
        }
    }
}

// ============================================================================
// Clipboard
// ============================================================================

pub fn clipboard_put(text: &str) {
    unsafe {
        if let Some(mut env) = get_jni_env() {
            if let Some(class) = get_bridge_class(&mut env) {
                if let Some(jstr) = to_jstring(&mut env, text) {
                    let j_obj = JObject::from(jstr);
                    let _ = env.call_static_method(
                        class,
                        "clipboardPut",
                        "(Ljava/lang/String;)V",
                        &[JValue::Object(&j_obj)],
                    );
                }
            }
        }
    }
}

pub fn clipboard_get<'a>(env_term: rustler::Env<'a>) -> Option<rustler::Term<'a>> {
    let value = unsafe {
        let mut env = get_jni_env()?;
        let class = get_bridge_class(&mut env)?;
        let val = env
            .call_static_method(class, "clipboardGet", "()Ljava/lang/String;", &[])
            .ok()?;
        let obj = val.l().ok()?;
        if obj.is_null() {
            None
        } else {
            let jstr: JString = obj.into();
            env.get_string(&jstr).ok().map(|s| s.to_string_lossy().to_string())
        }
    };
    Some(match value {
        Some(text) => (atom(env_term, "ok"), text).encode(env_term),
        None => atom(env_term, "empty"),
    })
}

// ============================================================================
// Share
// ============================================================================

pub fn share_text(text: &str) {
    unsafe {
        if let Some(mut env) = get_jni_env() {
            if let Some(class) = get_bridge_class(&mut env) {
                if let Some(jstr) = to_jstring(&mut env, text) {
                    let j_obj = JObject::from(jstr);
                    let _ = env.call_static_method(
                        class,
                        "shareText",
                        "(Ljava/lang/String;)V",
                        &[JValue::Object(&j_obj)],
                    );
                }
            }
        }
    }
}

// ============================================================================
// Background execution (foreground service)
// ============================================================================

pub fn background_start_service(name: &str, title: &str, body: &str) -> Result<(), &'static str> {
    unsafe {
        let mut env = get_jni_env().ok_or("not_configured")?;
        let class = get_bridge_class(&mut env).ok_or("not_configured")?;

        let jname = to_jstring(&mut env, name).ok_or("invalid_request")?;
        let jtitle = to_jstring(&mut env, title).ok_or("invalid_request")?;
        let jbody = to_jstring(&mut env, body).ok_or("invalid_request")?;

        let j_name = JObject::from(jname);
        let j_title = JObject::from(jtitle);
        let j_body = JObject::from(jbody);
        let args = [
            JValue::Object(&j_name),
            JValue::Object(&j_title),
            JValue::Object(&j_body),
        ];

        let result = env
            .call_static_method(
                class,
                "backgroundAcquire",
                "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;",
                &args,
            )
            .map_err(|_| "not_configured")?;

        let obj = result.l().map_err(|_| "unavailable")?;
        if obj.is_null() {
            return Err("unavailable");
        }
        let jstr: JString = obj.into();
        let value = env
            .get_string(&jstr)
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_else(|_| "error:unavailable".to_string());

        match value.as_str() {
            "ok" => Ok(()),
            "error:permission_denied" => Err("permission_denied"),
            "error:not_configured" => Err("not_configured"),
            "error:invalid_request" => Err("invalid_request"),
            "error:unsupported" => Err("unsupported"),
            _ => Err("unavailable"),
        }
    }
}

pub fn background_stop_service() -> Result<(), &'static str> {
    unsafe {
        let mut env = get_jni_env().ok_or("not_configured")?;
        let class = get_bridge_class(&mut env).ok_or("not_configured")?;

        let result = env
            .call_static_method(class, "backgroundRelease", "()Ljava/lang/String;", &[])
            .map_err(|_| "not_configured")?;
        let obj = result.l().map_err(|_| "unavailable")?;
        if obj.is_null() {
            return Ok(());
        }
        let jstr: JString = obj.into();
        let value = env
            .get_string(&jstr)
            .map(|s| s.to_string_lossy().to_string())
            .unwrap_or_else(|_| "ok".to_string());
        match value.as_str() {
            "ok" => Ok(()),
            "error:not_configured" => Err("not_configured"),
            "error:permission_denied" => Err("permission_denied"),
            _ => Err("unavailable"),
        }
    }
}

// ============================================================================
// Wakelock
// ============================================================================

pub fn wakelock_enable() {
    // Stub - requires JNIEnv from JavaVM
    eprintln!("[Dala] wakelock_enable called (requires JNIEnv)");
}

pub fn wakelock_enable_with_env(env: &mut JNIEnv) {
    if let Some(class) = get_bridge_class(env) {
        let method = "wakelockEnable";
        let sig = "()V";
        let _ = env.call_static_method(class, method, sig, &[]);
    }
}

pub fn wakelock_disable() {
    // Stub - requires JNIEnv from JavaVM
    eprintln!("[Dala] wakelock_disable called (requires JNIEnv)");
}

pub fn wakelock_disable_with_env(env: &mut JNIEnv) {
    if let Some(class) = get_bridge_class(env) {
        let method = "wakelockDisable";
        let sig = "()V";
        let _ = env.call_static_method(class, method, sig, &[]);
    }
}

pub fn wakelock_enabled() -> bool {
    // Stub - requires JNIEnv from JavaVM
    false
}

pub fn wakelock_enabled_with_env(env: &mut JNIEnv) -> bool {
    if let Some(class) = get_bridge_class(env) {
        let method = "wakelockIsEnabled";
        let sig = "()Z";
        if let Ok(val) = env.call_static_method(class, method, sig, &[]) {
            if let Ok(b) = val.z() {
                return b;
            }
        }
    }
    false
}

// ============================================================================
// WebView
// ============================================================================
// Note: Android WebView operations require JNIEnv from JavaVM.
// These functions are called from NIFs that have access to JNIEnv.

pub fn webview_eval_js(env: &mut JNIEnv, code: &str) {
    if let Some(class) = get_bridge_class(env) {
        let method = "evaluateJavascript";
        let sig = "(Ljava/lang/String;)V";
        if let Ok(code_jstring) = env.new_string(code) {
            let j_code = JObject::from(code_jstring);
            let args = [jni::objects::JValue::Object(&j_code)];
            let _ = env.call_static_method(class, method, sig, &args);
        }
    }
}

pub fn webview_post_message(env: &mut JNIEnv, json: &str) {
    if let Some(class) = get_bridge_class(env) {
        let method = "postMessage";
        let sig = "(Ljava/lang/String;)V";
        if let Ok(json_jstring) = env.new_string(json) {
            let j_json = JObject::from(json_jstring);
            let args = [jni::objects::JValue::Object(&j_json)];
            let _ = env.call_static_method(class, method, sig, &args);
        }
    }
}

pub fn webview_can_go_back(env: &mut JNIEnv) -> bool {
    if let Some(class) = get_bridge_class(env) {
        let method = "canGoBack";
        let sig = "()Z";
        if let Ok(val) = env.call_static_method(class, method, sig, &[]) {
            if let Ok(b) = val.z() {
                return b;
            }
        }
    }
    false
}

pub fn webview_go_back(env: &mut JNIEnv) {
    if let Some(class) = get_bridge_class(env) {
        let method = "goBack";
        let sig = "()V";
        let _ = env.call_static_method(class, method, sig, &[]);
    }
}

pub fn webview_screenshot(_env: &mut JNIEnv) -> bool {
    // TODO: Capture WebView content as PNG
    // 1. Get WebView instance from DalaBridge
    // 2. Call drawing cache or PixelCopy (API 26+)
    // 3. Compress to PNG and return data
    eprintln!("[Dala] webview_screenshot not yet implemented");
    false
}

// ============================================================================
// Bluetooth (BLE)
// ============================================================================
// Note: These functions need JNIEnv to call Android APIs.
// The actual implementation delegates to DalaBridge Java class which has
// access to the Android Bluetooth APIs.

pub fn bluetooth_state<'a>() -> &'a str {
    // Android: BluetoothAdapter state
    // States: STATE_OFF=10, STATE_TURNING_ON=11, STATE_ON=12, STATE_TURNING_OFF=13
    // This is a stub - in practice, we'd call through JNI to BluetoothAdapter.getState()
    // For now, return "unknown" since we can't access JNIEnv from this function signature
    "unknown"
}

// Internal helper that takes JNIEnv - called from NIFs that have env access
pub fn bluetooth_state_with_env(env: &mut JNIEnv) -> String {
    if let Some(class) = get_bridge_class(env) {
        let method = "bluetoothGetState";
        let sig = "()Ljava/lang/String;";
        if let Ok(val) = env.call_static_method(class, method, sig, &[]) {
            if let Ok(jstr) = val.l() {
                if let Ok(state) = env.get_string(&jstr.into()) {
                    return state.to_string_lossy().to_string();
                }
            }
        }
    }
    "unknown".to_string()
}

pub fn bluetooth_start_scan(services: &[String], timeout_ms: u64) {
    // Android: BluetoothLeScanner startScan
    // This function doesn't have JNIEnv - we need to refactor to pass it
    // For now, log that this needs JNIEnv
    eprintln!(
        "[Dala] bluetooth_start_scan needs JNIEnv - use bluetooth_start_scan_with_env instead"
    );
}

// Internal helper with JNIEnv access
pub fn bluetooth_start_scan_with_env(env: &mut JNIEnv, services: &[String], timeout_ms: u64) {
    if let Some(class) = get_bridge_class(env) {
        let method = "bluetoothStartScan";
        let sig = "(Ljava/util/List;J)V";

        // Create ArrayList of service UUIDs
        let array_list = if let Ok(list) = env.new_object("java/util/ArrayList", "()V", &[]) {
            list
        } else {
            eprintln!("[Dala] Failed to create ArrayList");
            return;
        };

        // Add services to list
        for service in services {
            if let Some(jstr) = to_jstring(env, service) {
                let _ = env.call_method(
                    &array_list,
                    "add",
                    "(Ljava/lang/Object;)Z",
                    &[JValue::Object(&JObject::from(jstr))],
                );
            }
        }

        let args = [JValue::Object(&array_list), JValue::Long(timeout_ms as i64)];

        match env.call_static_method(class, method, sig, &args) {
            Ok(_) => {}
            Err(e) => eprintln!("[Dala] bluetoothStartScan failed: {:?}", e),
        }
    }
}

pub fn bluetooth_stop_scan() {
    eprintln!("[Dala] bluetooth_stop_scan needs JNIEnv - use bluetooth_stop_scan_with_env instead");
}

pub fn bluetooth_stop_scan_with_env(env: &mut JNIEnv) {
    if let Some(class) = get_bridge_class(env) {
        let method = "bluetoothStopScan";
        let sig = "()V";
        let _ = env.call_static_method(class, method, sig, &[]);
    }
}

pub fn bluetooth_connect(device_id: &str) {
    eprintln!("[Dala] bluetooth_connect needs JNIEnv - use bluetooth_connect_with_env instead");
}

pub fn bluetooth_connect_with_env(env: &mut JNIEnv, device_id: &str) {
    if let Some(class) = get_bridge_class(env) {
        let method = "bluetoothConnect";
        let sig = "(Ljava/lang/String;)V";
        if let Some(jstr) = to_jstring(env, device_id) {
            let j_obj = JObject::from(jstr);
            let args = [JValue::Object(&j_obj)];
            match env.call_static_method(class, method, sig, &args) {
                Ok(_) => {}
                Err(e) => eprintln!("[Dala] bluetoothConnect failed: {:?}", e),
            }
        }
    }
}

pub fn bluetooth_disconnect(device_id: &str) {
    eprintln!(
        "[Dala] bluetooth_disconnect needs JNIEnv - use bluetooth_disconnect_with_env instead"
    );
}

pub fn bluetooth_disconnect_with_env(env: &mut JNIEnv, device_id: &str) {
    if let Some(class) = get_bridge_class(env) {
        let method = "bluetoothDisconnect";
        let sig = "(Ljava/lang/String;)V";
        if let Some(jstr) = to_jstring(env, device_id) {
            let j_obj = JObject::from(jstr);
            let args = [JValue::Object(&j_obj)];
            let _ = env.call_static_method(class, method, sig, &args);
        }
    }
}

pub fn bluetooth_discover_services(device_id: &str) {
    eprintln!("[Dala] bluetooth_discover_services needs JNIEnv - use bluetooth_discover_services_with_env instead");
}

pub fn bluetooth_discover_services_with_env(env: &mut JNIEnv, device_id: &str) {
    if let Some(class) = get_bridge_class(env) {
        let method = "bluetoothDiscoverServices";
        let sig = "(Ljava/lang/String;)V";
        if let Some(jstr) = to_jstring(env, device_id) {
            let j_obj = JObject::from(jstr);
            let args = [JValue::Object(&j_obj)];
            let _ = env.call_static_method(class, method, sig, &args);
        }
    }
}

pub fn bluetooth_read_characteristic(device_id: &str, service: &str, characteristic: &str) {
    eprintln!("[Dala] bluetooth_read_characteristic needs JNIEnv");
}

pub fn bluetooth_read_characteristic_with_env(
    env: &mut JNIEnv,
    device_id: &str,
    service: &str,
    characteristic: &str,
) {
    if let Some(class) = get_bridge_class(env) {
        let method = "bluetoothReadCharacteristic";
        let sig = "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V";
        if let (Some(dev), Some(srv), Some(chr)) = (
            to_jstring(env, device_id),
            to_jstring(env, service),
            to_jstring(env, characteristic),
        ) {
            let j_dev = JObject::from(dev);
            let j_srv = JObject::from(srv);
            let j_chr = JObject::from(chr);
            let args = [
                JValue::Object(&j_dev),
                JValue::Object(&j_srv),
                JValue::Object(&j_chr),
            ];
            let _ = env.call_static_method(class, method, sig, &args);
        }
    }
}

pub fn bluetooth_write_characteristic(
    device_id: &str,
    service: &str,
    characteristic: &str,
    value: &[u8],
) {
    eprintln!("[Dala] bluetooth_write_characteristic needs JNIEnv");
}

pub fn bluetooth_write_characteristic_with_env(
    env: &mut JNIEnv,
    device_id: &str,
    service: &str,
    characteristic: &str,
    value: &[u8],
) {
    if let Some(class) = get_bridge_class(env) {
        let method = "bluetoothWriteCharacteristic";
        let sig = "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;[B)V";
        if let (Some(dev), Some(srv), Some(chr)) = (
            to_jstring(env, device_id),
            to_jstring(env, service),
            to_jstring(env, characteristic),
        ) {
            // Create byte array
            let byte_array = match env.byte_array_from_slice(value) {
                Ok(arr) => arr,
                Err(e) => {
                    eprintln!("[Dala] Failed to create byte array: {:?}", e);
                    return;
                }
            };
            let j_dev = JObject::from(dev);
            let j_srv = JObject::from(srv);
            let j_chr = JObject::from(chr);
            let j_bytes = JObject::from(byte_array);
            let args = [
                JValue::Object(&j_dev),
                JValue::Object(&j_srv),
                JValue::Object(&j_chr),
                JValue::Object(&j_bytes),
            ];
            let _ = env.call_static_method(class, method, sig, &args);
        }
    }
}

pub fn bluetooth_subscribe(device_id: &str, service: &str, characteristic: &str) {
    eprintln!("[Dala] bluetooth_subscribe needs JNIEnv");
}

pub fn bluetooth_subscribe_with_env(
    env: &mut JNIEnv,
    device_id: &str,
    service: &str,
    characteristic: &str,
) {
    if let Some(class) = get_bridge_class(env) {
        let method = "bluetoothSubscribe";
        let sig = "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V";
        if let (Some(dev), Some(srv), Some(chr)) = (
            to_jstring(env, device_id),
            to_jstring(env, service),
            to_jstring(env, characteristic),
        ) {
            let j_dev = JObject::from(dev);
            let j_srv = JObject::from(srv);
            let j_chr = JObject::from(chr);
            let args = [
                JValue::Object(&j_dev),
                JValue::Object(&j_srv),
                JValue::Object(&j_chr),
            ];
            let _ = env.call_static_method(class, method, sig, &args);
        }
    }
}

pub fn bluetooth_unsubscribe(device_id: &str, service: &str, characteristic: &str) {
    eprintln!("[Dala] bluetooth_unsubscribe needs JNIEnv");
}

pub fn bluetooth_unsubscribe_with_env(
    env: &mut JNIEnv,
    device_id: &str,
    service: &str,
    characteristic: &str,
) {
    if let Some(class) = get_bridge_class(env) {
        let method = "bluetoothUnsubscribe";
        let sig = "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V";
        if let (Some(dev), Some(srv), Some(chr)) = (
            to_jstring(env, device_id),
            to_jstring(env, service),
            to_jstring(env, characteristic),
        ) {
            let j_dev = JObject::from(dev);
            let j_srv = JObject::from(srv);
            let j_chr = JObject::from(chr);
            let args = [
                JValue::Object(&j_dev),
                JValue::Object(&j_srv),
                JValue::Object(&j_chr),
            ];
            let _ = env.call_static_method(class, method, sig, &args);
        }
    }
}

// ============================================================================
// WiFi
// ============================================================================

pub fn wifi_current_network<'a>(env: Env<'a>) -> Term<'a> {
    // Android: WifiManager getConnectionInfo
    // Returns a map with: connected, ssid, bssid, ip, rssi

    unsafe {
        if let Some(mut jni_env) = get_jni_env() {
            // Call DalaBridge.getWifiInfo() which returns a String with JSON
            if let Some(class) = get_bridge_class(&mut jni_env) {
                let method = "getWifiInfo";
                let sig = "()Ljava/lang/String;";
                if let Ok(val) = jni_env.call_static_method(class, method, sig, &[]) {
                    if let Ok(jstring) = val.l() {
                        if let Ok(info_str) = jni_env.get_string(&JString::from(jstring)) {
                            let info: String = info_str.into();
                            // Parse the JSON string and convert to Erlang map
                            if let Ok(json) = serde_json::from_str::<serde_json::Value>(&info) {
                                let connected = json["connected"].as_bool().unwrap_or(false);
                                let ssid = json["ssid"].as_str().unwrap_or("");
                                let bssid = json["bssid"].as_str().unwrap_or("");
                                let ip = json["ip"].as_str().unwrap_or("");
                                let rssi = json["rssi"].as_i64().unwrap_or(0) as i32;

                                // Build Erlang map term
                                let keys: Vec<Term<'a>> = vec![
                                    atom(env, "connected"),
                                    atom(env, "ssid"),
                                    atom(env, "bssid"),
                                    atom(env, "ip"),
                                    atom(env, "rssi"),
                                ];
                                let values: Vec<Term<'a>> = vec![
                                    connected.encode(env),
                                    ssid.encode(env),
                                    bssid.encode(env),
                                    ip.encode(env),
                                    (rssi as i64).encode(env),
                                ];
                                let map = Term::map_from_term_arrays(env, &keys, &values)
                                    .unwrap_or_else(|_| Term::map_new(env));
                                return map;
                            }
                        }
                    }
                }
            }
        }
    }

    // Return unknown if we couldn't get the info
    atom(env, "unknown")
}

pub fn wifi_scan() {
    // Android: WifiManager startScan
    // Note: startScan() is deprecated in API 28+ but still works
    // Results come asynchronously via BroadcastReceiver
    // Requires ACCESS_FINE_LOCATION or ACCESS_COARSE_LOCATION permission

    unsafe {
        if let Some(mut jni_env) = get_jni_env() {
            if let Some(class) = get_bridge_class(&mut jni_env) {
                let method = "startWifiScan";
                let sig = "()V";
                let _ = jni_env.call_static_method(class, method, sig, &[]);
            }
        } else {
            eprintln!("[Dala] wifi_scan: could not get JNIEnv");
        }
    }
}

pub fn wifi_enable() {
    // Android: WifiManager setWifiEnabled(true)
    // Requires CHANGE_WIFI_STATE permission

    unsafe {
        if let Some(mut jni_env) = get_jni_env() {
            if let Some(class) = get_bridge_class(&mut jni_env) {
                let method = "setWifiEnabled";
                let sig = "(Z)V";
                let args = [JValue::Bool(1)]; // true = enable
                let _ = jni_env.call_static_method(class, method, sig, &args);
            }
        } else {
            eprintln!("[Dala] wifi_enable: could not get JNIEnv");
        }
    }
}

pub fn wifi_disable() {
    // Android: WifiManager setWifiEnabled(false)
    // Requires CHANGE_WIFI_STATE permission

    unsafe {
        if let Some(mut jni_env) = get_jni_env() {
            if let Some(class) = get_bridge_class(&mut jni_env) {
                let method = "setWifiEnabled";
                let sig = "(Z)V";
                let args = [JValue::Bool(0)]; // false = disable
                let _ = jni_env.call_static_method(class, method, sig, &args);
            }
        } else {
            eprintln!("[Dala] wifi_disable: could not get JNIEnv");
        }
    }
}

// ============================================================================
// Linking
// ============================================================================

pub fn linking_open_url(url: &str) {
    unsafe {
        if let Some(mut env) = get_jni_env() {
            if let Some(class) = get_bridge_class(&mut env) {
                if let Some(jstr) = to_jstring(&mut env, url) {
                    let j_obj = JObject::from(jstr);
                    let _ = env.call_static_method(
                        class,
                        "openUrl",
                        "(Ljava/lang/String;)V",
                        &[JValue::Object(&j_obj)],
                    );
                }
            }
        }
    }
}

pub fn linking_can_open<'a>(env: rustler::Env<'a>) -> rustler::Term<'a> {
    // TODO: Call DalaBridge.canOpenUrl(String) via JNI
    // For now, return true
    rustler::types::atom::Atom::from_str(env, "true")
        .unwrap()
        .to_term(env)
}

pub fn linking_initial_url<'a>(env: rustler::Env<'a>) -> rustler::Term<'a> {
    // TODO: Retrieve the launch intent data URI from DalaBridge
    // For now, return nil
    rustler::types::atom::Atom::from_str(env, "nil")
        .unwrap()
        .to_term(env)
}

// ============================================================================
// Motion Sensors (Accelerometer / Gyroscope)
// ============================================================================

pub fn motion_available() -> bool {
    unsafe {
        if let Some(mut jni_env) = get_jni_env() {
            if let Some(class) = get_bridge_class(&mut jni_env) {
                if let Ok(val) = jni_env.call_static_method(class, "isMotionAvailable", "()Z", &[])
                {
                    if let Ok(b) = val.z() {
                        return b;
                    }
                }
            }
        }
        false
    }
}

pub fn motion_start(sensors: &[String], interval_ms: u64) {
    unsafe {
        if let Some(mut jni_env) = get_jni_env() {
            if let Some(class) = get_bridge_class(&mut jni_env) {
                // Create ArrayList of sensor names
                let array_list = match jni_env.new_object("java/util/ArrayList", "()V", &[]) {
                    Ok(list) => list,
                    Err(e) => {
                        eprintln!("[Dala] Failed to create ArrayList: {:?}", e);
                        return;
                    }
                };
                for sensor in sensors {
                    if let Some(jstr) = to_jstring(&mut jni_env, sensor) {
                        let _ = jni_env.call_method(
                            &array_list,
                            "add",
                            "(Ljava/lang/Object;)Z",
                            &[JValue::Object(&JObject::from(jstr))],
                        );
                    }
                }
                let args = [JValue::Object(&array_list), JValue::Int(interval_ms as i32)];
                let _ = jni_env.call_static_method(
                    class,
                    "startMotionSensors",
                    "(Ljava/util/List;I)V",
                    &args,
                );
            }
        }
    }
}

pub fn motion_stop() {
    unsafe {
        if let Some(mut jni_env) = get_jni_env() {
            if let Some(class) = get_bridge_class(&mut jni_env) {
                let _ = jni_env.call_static_method(class, "stopMotionSensors", "()V", &[]);
            }
        }
    }
}

// ============================================================================
// NFC
// ============================================================================

pub fn nfc_available() -> bool {
    unsafe {
        if let Some(mut jni_env) = get_jni_env() {
            if let Some(class) = get_bridge_class(&mut jni_env) {
                if let Ok(val) = jni_env.call_static_method(class, "isNFCAvailable", "()Z", &[]) {
                    if let Ok(b) = val.z() {
                        return b;
                    }
                }
            }
        }
        false
    }
}

pub fn nfc_start_scan(_message: &str) {
    // Android NFC uses foreground dispatch from the Activity.
    // The Activity must call DalaBridge.startNFCScan(activity).
    // For now, log that this needs to be triggered from the Activity layer.
    eprintln!(
        "[Dala] nfc_start_scan: must be called from Activity via DalaBridge.startNFCScan(activity)"
    );
}

pub fn nfc_stop_scan() {
    eprintln!(
        "[Dala] nfc_stop_scan: must be called from Activity via DalaBridge.stopNFCScan(activity)"
    );
}

// ============================================================================
// JNI Native Methods - Callbacks from Java DalaBridge
// ============================================================================
// These functions are called from Java via JNI when BLE events occur.
// They need to deliver messages back to Elixir.

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeBluetoothDeviceFound(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    device_id: jni::objects::JString,
    name: jni::objects::JString,
    rssi: jni::sys::jint,
) {
    let device_id_str = match env.get_string(&device_id) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let name_str = match env.get_string(&name) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };

    eprintln!(
        "[Dala] BLE device found: {} ({}), RSSI: {}",
        device_id_str, name_str, rssi
    );
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::BluetoothDeviceFound {
        identifier: device_id_str,
        name: name_str,
        rssi: rssi as i32,
        advertisement: serde_json::json!({}),
    });
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeBluetoothStateChanged(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    state: jni::objects::JString,
) {
    let state_str = match env.get_string(&state) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    eprintln!("[Dala] BLE state changed: {}", state_str);
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::BluetoothStateChanged(state_str));
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeBluetoothConnected(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    device_id: jni::objects::JString,
) {
    let device_id_str = match env.get_string(&device_id) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    eprintln!("[Dala] BLE connected: {}", device_id_str);
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::BluetoothConnected(device_id_str));
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeBluetoothDisconnected(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    device_id: jni::objects::JString,
) {
    let device_id_str = match env.get_string(&device_id) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    eprintln!("[Dala] BLE disconnected: {}", device_id_str);
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::BluetoothDisconnected(device_id_str));
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeBluetoothServicesDiscovered(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    device_id: jni::objects::JString,
    services_json: jni::objects::JString,
) {
    let device_id_str = match env.get_string(&device_id) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let services_str = match env.get_string(&services_json) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    eprintln!(
        "[Dala] BLE services discovered for {}: {}",
        device_id_str, services_str
    );
    let services = crate::callbacks::parse_json_or_null(&services_str);
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::BluetoothServicesDiscovered {
        identifier: device_id_str,
        services,
    });
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeBluetoothCharacteristicRead(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    device_id: jni::objects::JString,
    service: jni::objects::JString,
    characteristic: jni::objects::JString,
    value: jni::objects::JByteArray,
) {
    let device_id_str = match env.get_string(&device_id) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let service_str = match env.get_string(&service) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let char_str = match env.get_string(&characteristic) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let value_bytes = match env.convert_byte_array(value) {
        Ok(v) => v,
        Err(_) => return,
    };
    eprintln!(
        "[Dala] BLE characteristic read: {}/{}/{} = {:?}",
        device_id_str, service_str, char_str, value_bytes
    );
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::BluetoothCharacteristicRead {
        identifier: device_id_str,
        service_uuid: service_str,
        characteristic_uuid: char_str,
        value: value_bytes,
    });
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeBluetoothCharacteristicWritten(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    device_id: jni::objects::JString,
    service: jni::objects::JString,
    characteristic: jni::objects::JString,
) {
    let device_id_str = match env.get_string(&device_id) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let service_str = match env.get_string(&service) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let char_str = match env.get_string(&characteristic) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    eprintln!(
        "[Dala] BLE characteristic written: {}/{}/{}",
        device_id_str, service_str, char_str
    );
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::BluetoothCharacteristicWritten {
        identifier: device_id_str,
        service_uuid: service_str,
        characteristic_uuid: char_str,
    });
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeBluetoothNotificationReceived(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    device_id: jni::objects::JString,
    service: jni::objects::JString,
    characteristic: jni::objects::JString,
    value: jni::objects::JByteArray,
) {
    let device_id_str = match env.get_string(&device_id) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let service_str = match env.get_string(&service) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let char_str = match env.get_string(&characteristic) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let value_bytes = match env.convert_byte_array(value) {
        Ok(v) => v,
        Err(_) => return,
    };
    eprintln!(
        "[Dala] BLE notification: {}/{}/{} = {:?}",
        device_id_str, service_str, char_str, value_bytes
    );
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::BluetoothNotificationReceived {
        identifier: device_id_str,
        service_uuid: service_str,
        characteristic_uuid: char_str,
        value: value_bytes,
    });
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeBluetoothConnectFailed(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    device_id: jni::objects::JString,
    error: jni::objects::JString,
) {
    let device_id_str = match env.get_string(&device_id) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let error_str = match env.get_string(&error) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    eprintln!("[Dala] BLE connect failed: {}: {}", device_id_str, error_str);
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::BluetoothConnectFailed {
        identifier: device_id_str,
        error: error_str,
    });
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeBluetoothOperationError(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    device_id: jni::objects::JString,
    operation: jni::objects::JString,
    error: jni::objects::JString,
) {
    let device_id_str = match env.get_string(&device_id) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let operation_str = match env.get_string(&operation) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let error_str = match env.get_string(&error) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    eprintln!("[Dala] BLE operation error: {} {}: {}", device_id_str, operation_str, error_str);
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::BluetoothOperationError {
        identifier: device_id_str,
        operation: operation_str,
        error: error_str,
    });
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeWifiStateChanged(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    info_json: jni::objects::JString,
) {
    let info = match env.get_string(&info_json) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let parsed = crate::callbacks::parse_json_or_null(&info);
    let connected = parsed.get("connected").and_then(|v| v.as_bool()).unwrap_or(false);
    let ssid = parsed.get("ssid").and_then(|v| v.as_str()).unwrap_or("").to_string();
    let bssid = parsed.get("bssid").and_then(|v| v.as_str()).unwrap_or("").to_string();
    let ip = parsed.get("ip").and_then(|v| v.as_str()).unwrap_or("").to_string();
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::WifiStateChanged { connected, ssid, bssid, ip });
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeWifiScanResult(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    results_json: jni::objects::JString,
) {
    let json = match env.get_string(&results_json) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let parsed = crate::callbacks::parse_json_or_null(&json);
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::WifiScanResult(parsed));
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeWifiScanError(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    error: jni::objects::JString,
) {
    let err = match env.get_string(&error) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::WifiScanError(err));
}

// ============================================================================
// JNI Native Methods — Motion & NFC callbacks from Java DalaBridge
// ============================================================================

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeMotionData(
    _env: jni::JNIEnv,
    _class: jni::objects::JClass,
    ax: jni::sys::jfloat,
    ay: jni::sys::jfloat,
    az: jni::sys::jfloat,
    gx: jni::sys::jfloat,
    gy: jni::sys::jfloat,
    gz: jni::sys::jfloat,
    timestamp: jni::sys::jlong,
) {
    eprintln!(
        "[Dala] motion data: accel=({:.2},{:.2},{:.2}) gyro=({:.2},{:.2},{:.2}) ts={}",
        ax, ay, az, gx, gy, gz, timestamp
    );
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::MotionSample {
        accel_x: ax as f64,
        accel_y: ay as f64,
        accel_z: az as f64,
        gyro_x: gx as f64,
        gyro_y: gy as f64,
        gyro_z: gz as f64,
        timestamp_ms: timestamp as i64,
    });
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeNFCTagDiscovered(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    tech: jni::objects::JString,
    payload: jni::objects::JString,
) {
    let tech_str = match env.get_string(&tech) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    let payload_str = match env.get_string(&payload) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    eprintln!(
        "[Dala] NFC tag discovered: tech={}, payload={}",
        tech_str, payload_str
    );
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::NfcTag {
        tech: tech_str,
        raw: payload_str,
    });
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeNFCError(
    mut env: jni::JNIEnv,
    _class: jni::objects::JClass,
    error: jni::objects::JString,
) {
    let error_str = match env.get_string(&error) {
        Ok(s) => s.to_string_lossy().to_string(),
        Err(_) => return,
    };
    eprintln!("[Dala] NFC error: {}", error_str);
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::NfcError(error_str));
}

// ============================================================================
// UI event senders (JNI → Rust → BEAM canonical event reference)
// ============================================================================

fn jni_string(env: &mut JNIEnv, value: &jni::objects::JString) -> Option<String> {
    env.get_string(value).ok().map(|s| s.to_string_lossy().to_string())
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeUiEventVoid(
    _env: JNIEnv,
    _class: JClass,
    reg_id: jni::sys::jlong,
    kind: jni::sys::jint,
) {
    let _ = crate::ffi::dispatch_ui_event(
        reg_id as u64,
        kind as u8,
        crate::common::UiEventPayload::Void,
    );
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeUiEventString(
    mut env: JNIEnv,
    _class: JClass,
    reg_id: jni::sys::jlong,
    kind: jni::sys::jint,
    value: jni::objects::JString,
) {
    let value = match jni_string(&mut env, &value) {
        Some(v) => v,
        None => return,
    };
    let _ = crate::ffi::dispatch_ui_event(
        reg_id as u64,
        kind as u8,
        crate::common::UiEventPayload::String(value),
    );
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeUiEventBool(
    _env: JNIEnv,
    _class: JClass,
    reg_id: jni::sys::jlong,
    kind: jni::sys::jint,
    value: jni::sys::jboolean,
) {
    let _ = crate::ffi::dispatch_ui_event(
        reg_id as u64,
        kind as u8,
        crate::common::UiEventPayload::Bool(value != 0),
    );
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeUiEventDouble(
    _env: JNIEnv,
    _class: JClass,
    reg_id: jni::sys::jlong,
    kind: jni::sys::jint,
    value: jni::sys::jdouble,
) {
    let _ = crate::ffi::dispatch_ui_event(
        reg_id as u64,
        kind as u8,
        crate::common::UiEventPayload::Float(value),
    );
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeUiEventJson(
    mut env: JNIEnv,
    _class: JClass,
    reg_id: jni::sys::jlong,
    kind: jni::sys::jint,
    json: jni::objects::JString,
) {
    let json = match jni_string(&mut env, &json) {
        Some(v) => v,
        None => return,
    };
    let payload = crate::common::UiEventPayload::from_json_str(&json);
    let _ = crate::ffi::dispatch_ui_event(reg_id as u64, kind as u8, payload);
}

#[no_mangle]
#[allow(non_snake_case)]
pub extern "C" fn Java_com_example_dala_DalaBridge_nativeUiComponentEvent(
    mut env: JNIEnv,
    _class: JClass,
    handle: jni::sys::jlong,
    event: jni::objects::JString,
    payload_json: jni::objects::JString,
) {
    let event = match jni_string(&mut env, &event) {
        Some(v) => v,
        None => return,
    };
    let payload = match jni_string(&mut env, &payload_json) {
        Some(v) => v,
        None => return,
    };
    if let Some(pid) = crate::common::component_pid(handle as u64) {
        let owned = rustler::env::OwnedEnv::new();
        let _ = owned.run(|e| {
            let msg = (
                crate::common::atom(e, "component_event"),
                event.as_str(),
                payload.as_str(),
            )
                .encode(e);
            e.send(&pid, msg)
        });
    }
}

// ============================================================================
// Locale / Language / Region
// ============================================================================

pub fn device_locale<'a>(env: Env<'a>) -> Term<'a> {
    unsafe {
        if let Some(mut jni_env) = get_jni_env() {
            if let Some(class) = get_bridge_class(&mut jni_env) {
                if let Ok(val) =
                    jni_env.call_static_method(class, "getLocale", "()Ljava/lang/String;", &[])
                {
                    if let Ok(jstring) = val.l() {
                        if let Ok(s) = jni_env.get_string(&JString::from(jstring)) {
                            let rust_str: String = s.into();
                            return rust_str.encode(env);
                        }
                    }
                }
            }
        }
        atom(env, "unknown")
    }
}

pub fn device_language<'a>(env: Env<'a>) -> Term<'a> {
    unsafe {
        if let Some(mut jni_env) = get_jni_env() {
            if let Some(class) = get_bridge_class(&mut jni_env) {
                if let Ok(val) =
                    jni_env.call_static_method(class, "getLanguage", "()Ljava/lang/String;", &[])
                {
                    if let Ok(jstring) = val.l() {
                        if let Ok(s) = jni_env.get_string(&JString::from(jstring)) {
                            let rust_str: String = s.into();
                            return rust_str.encode(env);
                        }
                    }
                }
            }
        }
        atom(env, "unknown")
    }
}

pub fn device_region<'a>(env: Env<'a>) -> Term<'a> {
    unsafe {
        if let Some(mut jni_env) = get_jni_env() {
            if let Some(class) = get_bridge_class(&mut jni_env) {
                if let Ok(val) =
                    jni_env.call_static_method(class, "getRegion", "()Ljava/lang/String;", &[])
                {
                    if let Ok(jstring) = val.l() {
                        if let Ok(s) = jni_env.get_string(&JString::from(jstring)) {
                            let rust_str: String = s.into();
                            return rust_str.encode(env);
                        }
                    }
                }
            }
        }
        atom(env, "unknown")
    }
}

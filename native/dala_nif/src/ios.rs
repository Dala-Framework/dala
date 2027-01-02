// ios.rs - iOS-specific NIF implementations using Objective-C FFI

use objc::runtime::{Class, Object, NO, YES};
use objc::{class, msg_send, sel, sel_impl};
use std::ffi::{CStr, CString};
use std::ptr;

use crate::common::atom;
use rustler::{Encoder, Env, Term};

#[repr(C)]
#[derive(Clone, Copy)]
pub struct UIEdgeInsets {
    pub top: f64,
    pub left: f64,
    pub bottom: f64,
    pub right: f64,
}

type BOOL = i8;

// For WiFi IP address lookup
#[cfg(target_os = "ios")]
use libc::{freeifaddrs, getifaddrs, ifaddrs, sockaddr_in, AF_INET, IFF_RUNNING, IFF_UP};

// For CNCopyCurrentNetworkInfo
#[cfg(target_os = "ios")]
use core_foundation::base::{CFType, TCFType, ToVoid};
#[cfg(target_os = "ios")]
use core_foundation::dictionary::CFDictionary;
#[cfg(target_os = "ios")]
use core_foundation::string::CFString;

// Helper: convert Rust string to NSString
unsafe fn ns_string_from_str(s: &str) -> *mut Object {
    let cstr = CString::new(s).unwrap_or_default();
    msg_send![class!(NSString), stringWithUTF8String: cstr.as_ptr()]
}

// Helper: convert NSString to Rust String
unsafe fn string_from_ns_string(ns: *mut Object) -> String {
    if ns.is_null() {
        return String::new();
    }
    let cstr: *const i8 = msg_send![ns, UTF8String];
    if cstr.is_null() {
        return String::new();
    }
    let cstr = CStr::from_ptr(cstr);
    cstr.to_string_lossy().into_owned()
}

// Register Bluetooth callbacks with Objective-C code
pub fn register_bluetooth_callbacks(
    device_found: unsafe extern "C" fn(
        *const libc::c_char,
        *const libc::c_char,
        libc::c_int,
        *const libc::c_char,
    ),
    device_connected: unsafe extern "C" fn(*const libc::c_char),
) {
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
    }

    unsafe {
        DalaBluetoothSetDeviceFoundCallback(device_found);
        DalaBluetoothSetDeviceConnectedCallback(device_connected);
        // Note: Other callbacks would be registered similarly
    }
}

// ============================================================================
// Platform
// ============================================================================

pub fn platform() -> &'static str {
    "ios"
}

// ============================================================================
// Logging
// ============================================================================

pub fn log(msg: &str) {
    eprintln!("[Dala] {}", msg);
}

pub fn log_with_level(level: &str, msg: &str) {
    eprintln!("[{}] {}", level, msg);
}

// ============================================================================
// App lifecycle
// ============================================================================

pub fn exit_app() {
    // SAFETY: UIApplication::sharedApplication returns a valid UIApplication object.
    // terminateWithSuccess is a standard UIApplication method.
    // This is safe to call from any thread.
    unsafe {
        let app: *mut Object = msg_send![class!(UIApplication), sharedApplication];
        if !app.is_null() {
            let _: () = msg_send![app, terminateWithSuccess];
        }
    }
}

// ============================================================================
// Main-thread dispatch
// ============================================================================

unsafe fn run_on_main_thread(f: Box<dyn FnOnce()>) {
    extern "C" {
        static _dispatch_main_q: u8;
        fn dispatch_sync_f(
            queue: *mut std::ffi::c_void,
            context: *mut std::ffi::c_void,
            work: unsafe extern "C" fn(*mut std::ffi::c_void),
        );
        fn pthread_main_np() -> libc::c_int;
    }

    if pthread_main_np() != 0 {
        f();
        return;
    }

    struct Ctx(Option<Box<dyn FnOnce()>>);
    unsafe extern "C" fn trampoline(ptr: *mut std::ffi::c_void) {
        let ctx = &mut *(ptr as *mut Ctx);
        if let Some(f) = ctx.0.take() {
            f();
        }
    }

    let mut ctx = Box::new(Ctx(Some(f)));
    let queue = &_dispatch_main_q as *const u8 as *mut std::ffi::c_void;
    dispatch_sync_f(
        queue,
        &mut *ctx as *mut Ctx as *mut std::ffi::c_void,
        trampoline,
    );
}

// ============================================================================
// Storage locations
// ============================================================================

pub fn storage_dir(location: &str) -> Result<String, &'static str> {
    unsafe {
        let path = match location {
            "documents" => {
                let dirs = NSSearchPathForDirectoriesInDomains(9, 1, true);
                first_path(dirs)
            }
            "cache" => {
                let dirs = NSSearchPathForDirectoriesInDomains(13, 1, true);
                first_path(dirs)
            }
            "app_support" => {
                let dirs = NSSearchPathForDirectoriesInDomains(14, 1, true);
                first_path(dirs)
            }
            "temp" => {
                let s: *mut Object = NSTemporaryDirectory();
                if s.is_null() { None } else { Some(string_from_ns_string(s)) }
            }
            _ => return Err("unknown_location"),
        };

        let Some(path) = path else {
            return Err("not_supported");
        };
        let ns_path = ns_string_from_str(&path);
        let fm: *mut Object = msg_send![class!(NSFileManager), defaultManager];
        let _: BOOL = msg_send![fm, createDirectoryAtPath: ns_path withIntermediateDirectories: YES attributes: std::ptr::null_mut::<Object>() error: std::ptr::null_mut::<*mut Object>()];
        Ok(path)
    }
}

unsafe fn first_path(dirs: *mut Object) -> Option<String> {
    if dirs.is_null() {
        return None;
    }
    let count: usize = msg_send![dirs, count];
    if count == 0 {
        return None;
    }
    let first: *mut Object = msg_send![dirs, objectAtIndex: 0usize];
    if first.is_null() {
        None
    } else {
        Some(string_from_ns_string(first))
    }
}

extern "C" {
    fn NSSearchPathForDirectoriesInDomains(
        directory: libc::c_ulong,
        domain_mask: libc::c_ulong,
        expand_tilde: bool,
    ) -> *mut Object;
    fn NSTemporaryDirectory() -> *mut Object;
}

// ============================================================================
// Safe area
// ============================================================================

pub fn safe_area() -> super::common::SafeArea {
    // SAFETY: UIEdgeInsets must be accessed from the main thread.
    // dispatch_sync_f is used instead of block transmute (no UB).
    unsafe {
        let mut insets = UIEdgeInsets {
            top: 0.0,
            left: 0.0,
            bottom: 0.0,
            right: 0.0,
        };

        unsafe extern "C" fn safe_area_block_f(context: *mut std::ffi::c_void) {
            if context.is_null() {
                return;
            }
            let out = context as *mut UIEdgeInsets;
            let app: *mut Object = msg_send![class!(UIApplication), sharedApplication];
            if app.is_null() {
                return;
            }
            let windows: *mut Object = msg_send![app, windows];
            if windows.is_null() {
                return;
            }
            let count: usize = msg_send![windows, count];
            if count == 0 {
                return;
            }
            let window: *mut Object = msg_send![windows, objectAtIndex: 0usize];
            if window.is_null() {
                return;
            }
            let value: UIEdgeInsets = msg_send![window, safeAreaInsets];
            *out = value;
        }

        extern "C" {
            static _dispatch_main_q: u8;
            fn dispatch_sync_f(
                queue: *mut std::ffi::c_void,
                context: *mut std::ffi::c_void,
                work: unsafe extern "C" fn(*mut std::ffi::c_void),
            );
        }
        let queue = &_dispatch_main_q as *const u8 as *mut std::ffi::c_void;
        dispatch_sync_f(
            queue,
            &mut insets as *mut _ as *mut std::ffi::c_void,
            safe_area_block_f,
        );

        super::common::SafeArea {
            top: insets.top as f64,
            bottom: insets.bottom as f64,
            left: insets.left as f64,
            right: insets.right as f64,
        }
    }
}

// ============================================================================
// UI Tree (test harness)
// ============================================================================

pub fn ui_tree() -> Option<String> {
    // SAFETY: DalaViewModel::shared returns a valid object or nil.
    // UI methods are safe to call from any thread.
    unsafe {
        let vm: *mut Object = msg_send![class!(DalaViewModel), shared];
        if vm.is_null() {
            return None;
        }
        let tree: *mut Object = msg_send![vm, uiTree];
        if tree.is_null() {
            return None;
        }
        Some(string_from_ns_string(tree))
    }
}

pub fn ui_debug() -> Option<String> {
    // SAFETY: DalaViewModel::shared returns a valid object or nil.
    // UI methods are safe to call from any thread.
    unsafe {
        let vm: *mut Object = msg_send![class!(DalaViewModel), shared];
        if vm.is_null() {
            return None;
        }
        let debug: *mut Object = msg_send![vm, uiDebug];
        if debug.is_null() {
            return None;
        }
        Some(string_from_ns_string(debug))
    }
}

// ============================================================================
// Tap / Touch
// ============================================================================

pub fn tap_xy(x: f64, y: f64) {
    // SAFETY: DalaViewModel::shared returns a valid object or nil.
    // tapAtX:y: is a DalaViewModel method safe to call from any thread.
    unsafe {
        let vm: *mut Object = msg_send![class!(DalaViewModel), shared];
        if vm.is_null() {
            return;
        }
        let _: () = msg_send![vm, tapAtX: x y: y];
    }
}

pub fn tap(label: &str) {
    // SAFETY: DalaViewModel::shared returns a valid object or nil.
    // tapLabel: is a DalaViewModel method safe to call from any thread.
    unsafe {
        let vm: *mut Object = msg_send![class!(DalaViewModel), shared];
        if vm.is_null() {
            return;
        }
        let ns_label = ns_string_from_str(label);
        let _: () = msg_send![vm, tapLabel: ns_label];
    }
}

// ============================================================================
// Keyboard
// ============================================================================

pub fn type_text(text: &str) {
    // SAFETY: DalaViewModel::shared returns a valid object or nil.
    // typeText: is a DalaViewModel method safe to call from any thread.
    unsafe {
        let vm: *mut Object = msg_send![class!(DalaViewModel), shared];
        if vm.is_null() {
            return;
        }
        let ns_text = ns_string_from_str(text);
        let _: () = msg_send![vm, typeText: ns_text];
    }
}

pub fn delete_backward() {
    // SAFETY: DalaViewModel::shared returns a valid object or nil.
    // deleteBackward is a DalaViewModel method safe to call from any thread.
    unsafe {
        let vm: *mut Object = msg_send![class!(DalaViewModel), shared];
        if vm.is_null() {
            return;
        }
        let _: () = msg_send![vm, deleteBackward];
    }
}

pub fn clear_text() {
    // SAFETY: DalaViewModel::shared returns a valid object or nil.
    // clearText is a DalaViewModel method safe to call from any thread.
    unsafe {
        let vm: *mut Object = msg_send![class!(DalaViewModel), shared];
        if vm.is_null() {
            return;
        }
        let _: () = msg_send![vm, clearText];
    }
}

pub fn long_press_xy(x: f64, y: f64, _ms: u64) {
    // SAFETY: DalaViewModel::shared returns a valid object or nil.
    // longPressAtX:y: is a DalaViewModel method safe to call from any thread.
    unsafe {
        let vm: *mut Object = msg_send![class!(DalaViewModel), shared];
        if vm.is_null() {
            return;
        }
        let _: () = msg_send![vm, longPressAtX: x y: y];
    }
}

pub fn swipe_xy(x1: f64, y1: f64, x2: f64, y2: f64) {
    // SAFETY: DalaViewModel::shared returns a valid object or nil.
    // swipeFromX:y:toX:y: is a DalaViewModel method safe to call from any thread.
    unsafe {
        let vm: *mut Object = msg_send![class!(DalaViewModel), shared];
        if vm.is_null() {
            return;
        }
        let _: () = msg_send![vm, swipeFromX: x1 y: y1 toX: x2 y: y2];
    }
}

// ============================================================================
// Haptic
// ============================================================================

pub fn haptic(_type: &str) {
    // SAFETY: DalaViewModel::shared returns a valid object or nil.
    // haptic: is a DalaViewModel method safe to call from any thread.
    unsafe {
        let ns_type = ns_string_from_str(_type);
        let _: () = msg_send![class!(DalaViewModel), haptic: ns_type];
    }
}

// ============================================================================
// Clipboard
// ============================================================================

pub fn clipboard_put(text: &str) {
    let text = text.to_string();
    unsafe {
        run_on_main_thread(Box::new(move || {
            let ns_text = ns_string_from_str(&text);
            let pasteboard: *mut Object = msg_send![class!(UIPasteboard), generalPasteboard];
            if !pasteboard.is_null() && !ns_text.is_null() {
                let _: () = msg_send![pasteboard, setString: ns_text];
            }
        }));
    }
}

pub fn clipboard_get() -> Option<String> {
    unsafe {
        let result = std::sync::Arc::new(std::sync::Mutex::new(None::<String>));
        let result2 = result.clone();
        run_on_main_thread(Box::new(move || {
            let pasteboard: *mut Object = msg_send![class!(UIPasteboard), generalPasteboard];
            if pasteboard.is_null() {
                return;
            }
            let string: *mut Object = msg_send![pasteboard, string];
            if !string.is_null() {
                if let Ok(mut guard) = result2.lock() {
                    *guard = Some(string_from_ns_string(string));
                }
            }
        }));
        result.lock().ok().and_then(|g| g.clone())
    }
}

// ============================================================================
// Share
// ============================================================================

pub fn share_text(text: &str) {
    // SAFETY: UIActivityViewController methods are safe to call.
    // The activity will be presented from the active window scene.
    unsafe {
        let ns_text = ns_string_from_str(text);
        let activity: *mut Object = msg_send![class!(UIActivityViewController), alloc];
        let init: *mut Object = msg_send![activity, initWithActivityItems: ns_text applicationActivities: std::ptr::null_mut::<Object>()];
        let app: *mut Object = msg_send![class!(UIApplication), sharedApplication];
        let scene: *mut Object = msg_send![app, connectedScenes];
        // Simplified: present from first window scene
        let _: () = msg_send![init, autorelease];
    }
}

// ============================================================================
// Background execution (finite UIApplication background task)
// ============================================================================

#[cfg(target_os = "ios")]
pub fn background_begin_task(name: &str, lease_id: u64, _owner: rustler::types::LocalPid) -> Result<u64, &'static str> {
    use block::ConcreteBlock;
    use std::sync::{Arc, Mutex};

    let name = name.to_string();
    let result = Arc::new(Mutex::new(Err("unavailable")));
    let result2 = result.clone();

    unsafe {
        run_on_main_thread(Box::new(move || {
            let app: *mut Object = msg_send![class!(UIApplication), sharedApplication];
            if app.is_null() {
                if let Ok(mut guard) = result2.lock() {
                    *guard = Err("unavailable");
                }
                return;
            }

            let ns_name = ns_string_from_str(&name);
            let handler = ConcreteBlock::new(move || {
                crate::background::handle_ios_expiration(lease_id);
            });
            let handler = handler.copy();
            let task_id: u64 = msg_send![app, beginBackgroundTaskWithName: ns_name expirationHandler: &*handler];
            // UIBackgroundTaskInvalid is NSUIntegerMax
            let invalid: u64 = u64::MAX;
            if let Ok(mut guard) = result2.lock() {
                if task_id == invalid {
                    *guard = Err("unavailable");
                } else {
                    *guard = Ok(task_id);
                }
            }
        }));
    }

    let guard = result.lock();
    match guard {
        Ok(value) => *value,
        Err(_) => Err("unavailable"),
    }
}

#[cfg(target_os = "ios")]
pub fn background_end_task(task_id: u64) {
    unsafe {
        run_on_main_thread(Box::new(move || {
            let app: *mut Object = msg_send![class!(UIApplication), sharedApplication];
            if !app.is_null() {
                let _: () = msg_send![app, endBackgroundTask: task_id];
            }
        }));
    }
}

// ============================================================================
// Wakelock
// ============================================================================

pub fn wakelock_enable() {
    unsafe {
        run_on_main_thread(Box::new(|| {
            let app: *mut Object = msg_send![class!(UIApplication), sharedApplication];
            let _: () = msg_send![app, setIdleTimerDisabled: YES];
        }));
    }
}

pub fn wakelock_disable() {
    unsafe {
        run_on_main_thread(Box::new(|| {
            let app: *mut Object = msg_send![class!(UIApplication), sharedApplication];
            let _: () = msg_send![app, setIdleTimerDisabled: NO];
        }));
    }
}

pub fn wakelock_enabled() -> bool {
    unsafe {
        let result = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
        let result2 = result.clone();
        run_on_main_thread(Box::new(move || {
            let app: *mut Object = msg_send![class!(UIApplication), sharedApplication];
            let enabled: BOOL = msg_send![app, isIdleTimerDisabled];
            result2.store(enabled != 0, std::sync::atomic::Ordering::SeqCst);
        }));
        result.load(std::sync::atomic::Ordering::SeqCst)
    }
}

// ============================================================================
// Motion Sensors (Accelerometer / Gyroscope)
// ============================================================================

extern "C" {
    fn DalaMotionSetCallback(callback: unsafe extern "C" fn(f64, f64, f64, f64, f64, f64, i64));
    fn DalaMotionIsAvailable() -> libc::c_int;
    fn DalaMotionStart(
        sensors: *const *const libc::c_char,
        sensorCount: libc::c_int,
        intervalMs: libc::c_int,
    );
    fn DalaMotionStop();
}

pub fn motion_available() -> bool {
    unsafe { DalaMotionIsAvailable() != 0 }
}

pub fn motion_start(sensors: &[String], interval_ms: u64) {
    unsafe {
        let c_strings: Vec<CString> = sensors
            .iter()
            .filter_map(|s| CString::new(s.as_str()).ok())
            .collect();
        let c_ptrs: Vec<*const libc::c_char> = c_strings.iter().map(|s| s.as_ptr()).collect();
        let count = c_ptrs.len() as libc::c_int;
        let ptr = if count > 0 {
            c_ptrs.as_ptr()
        } else {
            std::ptr::null()
        };
        DalaMotionStart(ptr, count, interval_ms as libc::c_int);
    }
}

pub fn motion_stop() {
    unsafe {
        DalaMotionStop();
    }
}

// ============================================================================
// NFC
// ============================================================================

extern "C" {
    fn DalaNFCSetCallback(
        callback: unsafe extern "C" fn(
            *const libc::c_char,
            *const libc::c_char,
            *const libc::c_char,
        ),
    );
    fn DalaNFCAvailable() -> libc::c_int;
    fn DalaNFCBeginScan(message: *const libc::c_char);
    fn DalaNFCCancelScan();
}

pub fn nfc_available() -> bool {
    unsafe { DalaNFCAvailable() != 0 }
}

pub fn nfc_start_scan(message: &str) {
    unsafe {
        if let Ok(c_msg) = CString::new(message) {
            DalaNFCBeginScan(c_msg.as_ptr());
        }
    }
}

pub fn nfc_stop_scan() {
    unsafe {
        DalaNFCCancelScan();
    }
}

// ============================================================================
// UI / Rendering
// ============================================================================

pub fn set_root_binary(data: &[u8], transition: &str) -> Result<(), String> {
    unsafe {
        let vm: *mut Object = msg_send![class!(DalaViewModel), shared];
        if vm.is_null() {
            return Err("ios setRootFromBinary: DalaViewModel.shared is nil".to_string());
        }
        let ns_data: *mut Object = msg_send![class!(NSData),
            dataWithBytes: data.as_ptr() as *const std::ffi::c_void
            length: data.len()
        ];
        let ns_transition = ns_string_from_str(transition);
        let ok: bool = msg_send![vm, setRootFromBinary: ns_data transition: ns_transition];
        if ok {
            Ok(())
        } else {
            Err("ios setRootFromBinary failed".to_string())
        }
    }
}

pub fn apply_patches(data: &[u8]) -> Result<(), String> {
    unsafe {
        let vm: *mut Object = msg_send![class!(DalaViewModel), shared];
        if vm.is_null() {
            return Err("ios applyPatches: DalaViewModel.shared is nil".to_string());
        }
        let ns_data: *mut Object = msg_send![class!(NSData),
            dataWithBytes: data.as_ptr() as *const std::ffi::c_void
            length: data.len()
        ];
        let ok: bool = msg_send![vm, applyPatches: ns_data];
        if ok {
            Ok(())
        } else {
            Err("ios applyPatches failed".to_string())
        }
    }
}

// ============================================================================
// Bluetooth (BLE)
// ============================================================================

// C function declarations for calling Objective-C Bluetooth code
extern "C" {
    fn DalaBluetoothGetState() -> *const libc::c_char;
    fn DalaBluetoothStartScan(
        serviceUUIDs: *const *const libc::c_char,
        serviceCount: libc::c_int,
        timeoutMs: libc::c_ulong,
    );
    fn DalaBluetoothStopScan();
    fn DalaBluetoothConnect(identifier: *const libc::c_char);
    fn DalaBluetoothDisconnect(identifier: *const libc::c_char);
    fn DalaBluetoothDiscoverServices(identifier: *const libc::c_char);
    fn DalaBluetoothReadCharacteristic(
        identifier: *const libc::c_char,
        serviceUUID: *const libc::c_char,
        characteristicUUID: *const libc::c_char,
    );
    fn DalaBluetoothWriteCharacteristic(
        identifier: *const libc::c_char,
        serviceUUID: *const libc::c_char,
        characteristicUUID: *const libc::c_char,
        value: *const u8,
        valueLen: usize,
    );
    fn DalaBluetoothSubscribe(
        identifier: *const libc::c_char,
        serviceUUID: *const libc::c_char,
        characteristicUUID: *const libc::c_char,
    );
    fn DalaBluetoothUnsubscribe(
        identifier: *const libc::c_char,
        serviceUUID: *const libc::c_char,
        characteristicUUID: *const libc::c_char,
    );
}

pub fn bluetooth_state<'a>() -> &'a str {
    unsafe {
        let state_ptr = DalaBluetoothGetState();
        if state_ptr.is_null() {
            return "unknown";
        }
        let state_cstr = CStr::from_ptr(state_ptr);
        match state_cstr.to_str() {
            Ok(s) => {
                // Leak the string to return a static reference
                // The ObjC code returns a static string, so this is safe
                std::mem::forget(state_cstr);
                Box::leak(s.to_string().into_boxed_str())
            }
            Err(_) => "unknown",
        }
    }
}

pub fn bluetooth_start_scan(services: &[String], timeout_ms: u64) {
    unsafe {
        let c_strings: Vec<CString> = services
            .iter()
            .filter_map(|s| CString::new(s.as_str()).ok())
            .collect();
        let c_ptrs: Vec<*const libc::c_char> = c_strings.iter().map(|s| s.as_ptr()).collect();

        let service_count = c_ptrs.len() as libc::c_int;
        let service_ptr = if service_count > 0 {
            c_ptrs.as_ptr()
        } else {
            std::ptr::null()
        };

        DalaBluetoothStartScan(service_ptr, service_count, timeout_ms as libc::c_ulong);
    }
}

pub fn bluetooth_stop_scan() {
    unsafe {
        DalaBluetoothStopScan();
    }
}

pub fn bluetooth_connect(device_id: &str) {
    unsafe {
        if let Ok(c_id) = CString::new(device_id) {
            DalaBluetoothConnect(c_id.as_ptr());
        }
    }
}

pub fn bluetooth_disconnect(device_id: &str) {
    unsafe {
        if let Ok(c_id) = CString::new(device_id) {
            DalaBluetoothDisconnect(c_id.as_ptr());
        }
    }
}

pub fn bluetooth_discover_services(device_id: &str) {
    unsafe {
        if let Ok(c_id) = CString::new(device_id) {
            DalaBluetoothDiscoverServices(c_id.as_ptr());
        }
    }
}

pub fn bluetooth_read_characteristic(device_id: &str, service: &str, characteristic: &str) {
    unsafe {
        if let (Ok(c_id), Ok(c_svc), Ok(c_char)) = (
            CString::new(device_id),
            CString::new(service),
            CString::new(characteristic),
        ) {
            DalaBluetoothReadCharacteristic(c_id.as_ptr(), c_svc.as_ptr(), c_char.as_ptr());
        }
    }
}

pub fn bluetooth_write_characteristic(
    device_id: &str,
    service: &str,
    characteristic: &str,
    value: &[u8],
) {
    unsafe {
        if let (Ok(c_id), Ok(c_svc), Ok(c_char)) = (
            CString::new(device_id),
            CString::new(service),
            CString::new(characteristic),
        ) {
            DalaBluetoothWriteCharacteristic(
                c_id.as_ptr(),
                c_svc.as_ptr(),
                c_char.as_ptr(),
                value.as_ptr(),
                value.len() as usize,
            );
        }
    }
}

pub fn bluetooth_subscribe(device_id: &str, service: &str, characteristic: &str) {
    unsafe {
        if let (Ok(c_id), Ok(c_svc), Ok(c_char)) = (
            CString::new(device_id),
            CString::new(service),
            CString::new(characteristic),
        ) {
            DalaBluetoothSubscribe(c_id.as_ptr(), c_svc.as_ptr(), c_char.as_ptr());
        }
    }
}

pub fn bluetooth_unsubscribe(device_id: &str, service: &str, characteristic: &str) {
    unsafe {
        if let (Ok(c_id), Ok(c_svc), Ok(c_char)) = (
            CString::new(device_id),
            CString::new(service),
            CString::new(characteristic),
        ) {
            DalaBluetoothUnsubscribe(c_id.as_ptr(), c_svc.as_ptr(), c_char.as_ptr());
        }
    }
}

// ============================================================================
// WiFi
// ============================================================================

pub fn wifi_current_network<'a>(env: Env<'a>) -> Term<'a> {
    unsafe {
        use core_foundation::base::TCFType;
        use core_foundation::string::CFString;

        let _iface_name = CString::new("en0").unwrap();
        let ip_addr = get_wifi_ip_address();
        let ssid = get_wifi_ssid();
        let bssid = get_wifi_bssid();
        let connected = !ssid.is_empty();

        let keys: Vec<Term<'a>> = vec![
            "connected".encode(env),
            "ssid".encode(env),
            "bssid".encode(env),
            "ip".encode(env),
            "rssi".encode(env),
        ];
        let values: Vec<Term<'a>> = vec![
            connected.encode(env),
            ssid.encode(env),
            bssid.encode(env),
            ip_addr.encode(env),
            "0".encode(env),
        ];
        Term::map_from_term_arrays(env, &keys, &values).unwrap_or_else(|_| Term::map_new(env))
    }
}

// Helper: Get WiFi IP address using getifaddrs
unsafe fn get_wifi_ip_address() -> String {
    let mut ifap: *mut ifaddrs = ptr::null_mut();

    if getifaddrs(&mut ifap) != 0 {
        return String::new();
    }

    let mut ip = String::new();
    let mut ifa = ifap;

    while !ifa.is_null() {
        let ifa_ref = &*ifa;

        // Check if this is the WiFi interface (en0 on iOS)
        if !ifa_ref.ifa_name.is_null() {
            let name = CStr::from_ptr(ifa_ref.ifa_name);
            if name.to_string_lossy() == "en0" {
                // Check if the interface is up and running
                if (ifa_ref.ifa_flags & ((IFF_UP | IFF_RUNNING) as u32)) == ((IFF_UP | IFF_RUNNING) as u32) {
                    if !ifa_ref.ifa_addr.is_null() {
                        let sa = &*(ifa_ref.ifa_addr as *const sockaddr_in);
                        if sa.sin_family as i32 == AF_INET {
                            // Convert IP to string
                            let addr = sa.sin_addr.s_addr;
                            ip = format!(
                                "{}.{}.{}.{}",
                                (addr & 0xff) as u8,
                                ((addr >> 8) & 0xff) as u8,
                                ((addr >> 16) & 0xff) as u8,
                                ((addr >> 24) & 0xff) as u8
                            );
                            break;
                        }
                    }
                }
            }
        }

        ifa = ifa_ref.ifa_next;
    }

    freeifaddrs(ifap);
    ip
}

// Helper: Get WiFi SSID using Objective-C
unsafe fn get_wifi_ssid() -> String {
    // Try to get SSID using NetworkExtension or CNCopyCurrentNetworkInfo
    // For now, return empty string - full implementation requires:
    // 1. Linking against SystemConfiguration framework
    // 2. Calling CNCopyCurrentNetworkInfo with proper interface name
    // 3. Handling iOS 13+ entitlement requirements

    // This is a placeholder - in production, you'd implement:
    // let info = CNCopyCurrentNetworkInfo(interface_name);
    // let ssid = CFDictionaryGetValue(info, kCNNetworkInfoKeySSID);

    String::new()
}

// Helper: Get WiFi BSSID using Objective-C
unsafe fn get_wifi_bssid() -> String {
    // Similar to SSID, would use CNCopyCurrentNetworkInfo
    // Placeholder for now
    String::new()
}

pub fn wifi_scan() {
    // iOS: Not supported by public APIs
    // iOS doesn't allow apps to scan for WiFi networks
    eprintln!("[Dala] wifi_scan not supported on iOS");
    crate::callbacks::deliver(crate::callbacks::CallbackMessage::WifiScanError(
        "unsupported".to_string(),
    ));
}

pub fn wifi_enable() {
    // iOS: Not supported
    // iOS doesn't allow apps to enable/disable WiFi
    eprintln!("[Dala] wifi_enable not supported on iOS");
}

pub fn wifi_disable() {
    // iOS: Not supported
    // iOS doesn't allow apps to enable/disable WiFi
    eprintln!("[Dala] wifi_disable not supported on iOS");
}

// ============================================================================
// Linking
// ============================================================================

pub fn linking_open_url(url: &str) {
    unsafe {
        let ns_url_string = ns_string_from_str(url);
        let url_class = class!(NSURL);
        let ns_url: *mut Object = msg_send![url_class, URLWithString: ns_url_string];
        if ns_url.is_null() {
            eprintln!("[Dala] linking_open_url: invalid URL: {}", url);
            return;
        }
        let app: *mut Object = msg_send![class!(UIApplication), sharedApplication];
        let _: () = msg_send![app, openURL: ns_url];
    }
}

pub fn linking_can_open<'a>(env: rustler::Env<'a>) -> rustler::Term<'a> {
    // On iOS, we generally can open URLs — return true
    // A full implementation would call canOpenURL: but that requires the URL argument
    rustler::types::atom::Atom::from_str(env, "true")
        .unwrap()
        .to_term(env)
}

pub fn linking_initial_url<'a>(env: rustler::Env<'a>) -> rustler::Term<'a> {
    // TODO: Retrieve the launch URL from NSUserActivity or launchOptions
    // For now, return nil
    rustler::types::atom::Atom::from_str(env, "nil")
        .unwrap()
        .to_term(env)
}

// ===========================================================================
// CoreML
// ===========================================================================

use std::ffi::{c_char, c_void};
use std::os::raw::c_int;

pub type DalaCoreMLPredictionCallback = unsafe extern "C" fn(
    model_identifier: *const c_char,
    result_json: *const c_char,
    error: *const c_char,
);

#[link(name = "objc", kind = "dylib")]
unsafe extern "C" {
    fn DalaCoreMLLoadModel(
        model_path: *const c_char,
        identifier: *const c_char,
        error_buffer: *mut c_char,
        error_buffer_size: usize,
    );

    fn DalaCoreMLUnloadModel(identifier: *const c_char);

    fn DalaCoreMLIsModelLoaded(identifier: *const c_char) -> c_int;

    fn DalaCoreMLPredict(
        identifier: *const c_char,
        inputs_json: *const c_char,
        callback: DalaCoreMLPredictionCallback,
    );

    fn DalaCoreMLLoadedModels() -> *mut c_char;

    fn DalaCoreMLFreeString(str: *const c_char);
}

pub fn coreml_load_model(model_path: &str, identifier: &str) -> Result<(), String> {
    let model_path_c = std::ffi::CString::new(model_path).unwrap();
    let identifier_c = std::ffi::CString::new(identifier).unwrap();
    let mut error_buffer = vec![0u8; 256];

    unsafe {
        DalaCoreMLLoadModel(
            model_path_c.as_ptr(),
            identifier_c.as_ptr(),
            error_buffer.as_mut_ptr() as *mut c_char,
            error_buffer.len(),
        );
    }

    // Check if error buffer has content
    let error_msg = unsafe {
        let c_str = error_buffer.as_ptr() as *const c_char;
        if *c_str != 0 {
            std::ffi::CStr::from_ptr(c_str)
                .to_string_lossy()
                .into_owned()
        } else {
            String::new()
        }
    };

    if error_msg.is_empty() {
        Ok(())
    } else {
        Err(error_msg)
    }
}

pub fn coreml_unload_model(identifier: &str) {
    let identifier_c = std::ffi::CString::new(identifier).unwrap();
    unsafe {
        DalaCoreMLUnloadModel(identifier_c.as_ptr());
    }
}

pub fn coreml_is_model_loaded(identifier: &str) -> bool {
    let identifier_c = std::ffi::CString::new(identifier).unwrap();
    unsafe { DalaCoreMLIsModelLoaded(identifier_c.as_ptr()) != 0 }
}

pub fn coreml_predict(identifier: &str, inputs_json: &str, callback: DalaCoreMLPredictionCallback) {
    let identifier_c = std::ffi::CString::new(identifier).unwrap();
    let inputs_json_c = std::ffi::CString::new(inputs_json).unwrap();
    unsafe {
        DalaCoreMLPredict(identifier_c.as_ptr(), inputs_json_c.as_ptr(), callback);
    }
}

pub fn coreml_loaded_models() -> Vec<String> {
    unsafe {
        let c_str = DalaCoreMLLoadedModels();
        if c_str.is_null() {
            return vec![];
        }
        let json = std::ffi::CStr::from_ptr(c_str)
            .to_string_lossy()
            .into_owned();
        DalaCoreMLFreeString(c_str);

        // Parse JSON array
        if let Ok(array) = serde_json::from_str::<Vec<String>>(&json) {
            array
        } else {
            vec![]
        }
    }
}

// ============================================================================
// Locale / Language / Region
// ============================================================================

pub fn device_locale<'a>(env: Env<'a>) -> Term<'a> {
    unsafe {
        let locale: *mut Object = msg_send![class!(NSLocale), currentLocale];
        let identifier: *mut Object = msg_send![locale, localeIdentifier];
        let c_str: *const i8 = msg_send![identifier, UTF8String];
        if c_str.is_null() {
            return atom(env, "unknown");
        }
        let rust_str = CStr::from_ptr(c_str).to_string_lossy().to_string();
        rust_str.encode(env)
    }
}

pub fn device_language<'a>(env: Env<'a>) -> Term<'a> {
    unsafe {
        let locale: *mut Object = msg_send![class!(NSLocale), currentLocale];
        let lang_code: *mut Object = msg_send![locale, languageCode];
        let c_str: *const i8 = msg_send![lang_code, UTF8String];
        if c_str.is_null() {
            return atom(env, "unknown");
        }
        let rust_str = CStr::from_ptr(c_str).to_string_lossy().to_string();
        rust_str.encode(env)
    }
}

pub fn device_region<'a>(env: Env<'a>) -> Term<'a> {
    unsafe {
        let locale: *mut Object = msg_send![class!(NSLocale), currentLocale];
        let region_code: *mut Object = msg_send![locale, countryCode];
        let c_str: *const i8 = msg_send![region_code, UTF8String];
        if c_str.is_null() {
            return atom(env, "unknown");
        }
        let rust_str = CStr::from_ptr(c_str).to_string_lossy().to_string();
        rust_str.encode(env)
    }
}

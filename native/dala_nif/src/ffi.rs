// Native-to-BEAM FFI callbacks used by iOS (ObjC/Swift) and Android (JNI)
// to deliver UI and device events back into the running BEAM node.

use crate::callbacks;
use crate::common::{
    atom, component_pid, event_dispatcher, register_component_internal, UiEventPayload,
};
use crate::protocol_generated::event_kind_name;
use rustler::env::OwnedEnv;
use rustler::types::LocalPid;
use rustler::{Encoder, Env, Term};
use std::ffi::CStr;
use std::os::raw::{c_char, c_int};

fn c_string(ptr: *const c_char) -> String {
    if ptr.is_null() {
        return String::new();
    }
    unsafe { CStr::from_ptr(ptr) }.to_string_lossy().into_owned()
}

fn json_to_term<'a>(env: Env<'a>, value: &serde_json::Value) -> Term<'a> {
    match value {
        serde_json::Value::Null => atom(env, "nil"),
        serde_json::Value::Bool(b) => b.encode(env),
        serde_json::Value::Number(n) => {
            if let Some(i) = n.as_i64() {
                i.encode(env)
            } else {
                n.as_f64().unwrap_or(0.0).encode(env)
            }
        }
        serde_json::Value::String(s) => s.as_str().encode(env),
        serde_json::Value::Array(items) => {
            items.iter().map(|i| json_to_term(env, i)).collect::<Vec<_>>().encode(env)
        }
        serde_json::Value::Object(map) => {
            let keys: Vec<Term<'a>> = map.keys().map(|k| k.as_str().encode(env)).collect();
            let values: Vec<Term<'a>> = map
                .values()
                .map(|v| json_to_term(env, v))
                .collect();
            Term::map_from_term_arrays(env, &keys, &values)
                .unwrap_or_else(|_| Term::map_new(env))
        }
    }
}

#[allow(dead_code)]
fn parse_json_term<'a>(env: Env<'a>, json: &str) -> Term<'a> {
    match serde_json::from_str::<serde_json::Value>(json) {
        Ok(value) => json_to_term(env, &value),
        Err(_) => json.encode(env),
    }
}

fn send_to_pid<F>(pid: LocalPid, build: F)
where
    F: FnOnce(Env) -> Term,
{
    let owned = OwnedEnv::new();
    let _ = owned.run(|env| {
        let msg = build(env);
        let _ = env.send(&pid, msg);
    });
}

fn send_to_screen<F>(build: F)
where
    F: FnOnce(Env) -> Term,
{
    let owned = OwnedEnv::new();
    let _ = owned.run(|env| {
        if let Some(pid) = env.whereis_pid(atom(env, "dala_screen")) {
            let msg = build(env);
            let _ = env.send(&pid, msg);
        }
    });
}

fn send_to_dispatcher_or_screen<F>(build: F)
where
    F: FnOnce(Env) -> Term,
{
    if let Some(pid) = callbacks::dispatcher() {
        send_to_pid(pid, build);
    } else {
        send_to_screen(build);
    }
}

fn encode_ui_event_payload<'a>(env: Env<'a>, payload: &UiEventPayload) -> Term<'a> {
    match payload {
        UiEventPayload::Void => atom(env, "nil"),
        UiEventPayload::String(value) => value.as_str().encode(env),
        UiEventPayload::Bool(value) => value.encode(env),
        UiEventPayload::Float(value) => value.encode(env),
        UiEventPayload::Json(value) => json_to_term(env, value),
    }
}

/// Deliver a canonical native UI event reference to the registered dispatcher
/// (the active screen process). Returns false when dropped (unknown kind or no
/// dispatcher), true when the message was handed to the BEAM.
pub fn dispatch_ui_event(reg_id: u64, kind: u8, payload: UiEventPayload) -> bool {
    if event_kind_name(kind).is_none() {
        return false;
    }

    let pid = match event_dispatcher() {
        Some(pid) => pid,
        None => return false,
    };

    let mut env = OwnedEnv::new();
    env.send_and_clear(&pid, |env| {
        (
            atom(env, "dala_native_event"),
            reg_id,
            kind,
            encode_ui_event_payload(env, &payload),
        )
            .encode(env)
    })
    .is_ok()
}

// ── Registration helpers used by the NIF layer ────────────────────────────────

#[allow(dead_code)]
pub fn register_component_target(pid_term: Term) -> Result<u64, rustler::Error> {
    let pid: LocalPid = pid_term.decode()?;
    Ok(register_component_internal(Some(pid)))
}

// ── UI event senders (single authoritative C ABI) ─────────────────────────────

#[no_mangle]
pub extern "C" fn dala_ui_event_void(reg_id: u64, kind: u8) {
    let _ = dispatch_ui_event(reg_id, kind, UiEventPayload::Void);
}

#[no_mangle]
pub extern "C" fn dala_ui_event_string(reg_id: u64, kind: u8, value: *const c_char) {
    let value = c_string(value);
    let _ = dispatch_ui_event(reg_id, kind, UiEventPayload::String(value));
}

#[no_mangle]
pub extern "C" fn dala_ui_event_bool(reg_id: u64, kind: u8, value: c_int) {
    let _ = dispatch_ui_event(reg_id, kind, UiEventPayload::Bool(value != 0));
}

#[no_mangle]
pub extern "C" fn dala_ui_event_double(reg_id: u64, kind: u8, value: f64) {
    let _ = dispatch_ui_event(reg_id, kind, UiEventPayload::Float(value));
}

#[no_mangle]
pub extern "C" fn dala_ui_event_json(reg_id: u64, kind: u8, json: *const c_char) {
    let json = c_string(json);
    let payload = UiEventPayload::from_json_str(&json);
    let _ = dispatch_ui_event(reg_id, kind, payload);
}

#[no_mangle]
pub extern "C" fn dala_ui_component_event(
    handle: u64,
    event: *const c_char,
    payload_json: *const c_char,
) {
    let event = c_string(event);
    let payload = c_string(payload_json);
    if let Some(pid) = component_pid(handle) {
        send_to_pid(pid, move |env| {
            (
                atom(env, "component_event"),
                event.as_str(),
                payload.as_str(),
            )
                .encode(env)
        });
    }
}

// ── Navigation / system back ──────────────────────────────────────────────────

#[no_mangle]
pub extern "C" fn dala_handle_back() {
    send_to_screen(|env| (atom(env, "dala"), atom(env, "back")).encode(env));
}

// ── WebView callbacks (iOS signatures) ────────────────────────────────────────

#[cfg(target_os = "ios")]
#[no_mangle]
pub extern "C" fn dala_deliver_webview_message(json_utf8: *const c_char) {
    let json = c_string(json_utf8);
    send_to_screen(move |env| {
        (
            atom(env, "webview"),
            atom(env, "message"),
            parse_json_term(env, &json),
        )
            .encode(env)
    });
}

#[cfg(target_os = "ios")]
#[no_mangle]
pub extern "C" fn dala_deliver_webview_blocked(url_utf8: *const c_char) {
    let url = c_string(url_utf8);
    send_to_screen(move |env| {
        (
            atom(env, "webview"),
            atom(env, "blocked"),
            url.as_str(),
        )
            .encode(env)
    });
}

#[cfg(target_os = "ios")]
#[no_mangle]
pub extern "C" fn dala_deliver_webview_eval_result(json_utf8: *const c_char) {
    let json = c_string(json_utf8);
    send_to_screen(move |env| {
        (
            atom(env, "webview"),
            atom(env, "eval_result"),
            parse_json_term(env, &json),
        )
            .encode(env)
    });
}

#[cfg(target_os = "ios")]
#[no_mangle]
pub extern "C" fn dala_notify_color_scheme(scheme: *const c_char) {
    let scheme = c_string(scheme);
    send_to_dispatcher_or_screen(move |env| {
        let scheme_atom = if scheme == "dark" { "dark" } else { "light" };
        (
            atom(env, "dala_device"),
            atom(env, "color_scheme_changed"),
            atom(env, scheme_atom),
        )
            .encode(env)
    });
}

#[cfg(target_os = "android")]
#[no_mangle]
pub extern "C" fn dala_send_color_scheme_changed(scheme: *const c_char) {
    let scheme = c_string(scheme);
    send_to_dispatcher_or_screen(move |env| {
        let scheme_atom = if scheme == "dark" { "dark" } else { "light" };
        (
            atom(env, "dala_device"),
            atom(env, "color_scheme_changed"),
            atom(env, scheme_atom),
        )
            .encode(env)
    });
}

// ── Device / media result delivery ────────────────────────────────────────────

#[no_mangle]
pub extern "C" fn dala_deliver_alert_action(action: *const c_char) {
    let action = c_string(action);
    send_to_screen(move |env| {
        let action_atom = if action.is_empty() { "dismiss" } else { action.as_str() };
        (atom(env, "alert"), atom(env, action_atom)).encode(env)
    });
}

#[no_mangle]
pub extern "C" fn dala_set_launch_notification(json: *const c_char) {
    let json = c_string(json);
    if json.is_empty() {
        return;
    }
    send_to_dispatcher_or_screen(move |env| {
        (
            atom(env, "dala_launch_notification"),
            json.as_str(),
        )
            .encode(env)
    });
}

#[cfg(target_os = "ios")]
#[no_mangle]
pub extern "C" fn dala_set_startup_phase(phase: *const c_char) {
    let phase = c_string(phase);
    crate::common::platform_log(&format!("startup phase: {}", phase));
}

#[cfg(target_os = "ios")]
#[no_mangle]
pub extern "C" fn dala_set_startup_error(error: *const c_char) {
    let error = c_string(error);
    crate::common::platform_log(&format!("startup error: {}", error));
}

#[cfg(target_os = "android")]
#[no_mangle]
pub extern "C" fn dala_deliver_atom2(pid: i64, a1: *const c_char, a2: *const c_char) {
    let a1 = c_string(a1);
    let a2 = c_string(a2);
    let _ = pid;
    send_to_dispatcher_or_screen(move |env| {
        (
            atom(env, &a1),
            atom(env, &a2),
        )
            .encode(env)
    });
}

#[cfg(target_os = "android")]
#[no_mangle]
pub extern "C" fn dala_deliver_atom3(
    pid: i64,
    a1: *const c_char,
    a2: *const c_char,
    a3: *const c_char,
) {
    let a1 = c_string(a1);
    let a2 = c_string(a2);
    let a3 = c_string(a3);
    let _ = pid;
    send_to_dispatcher_or_screen(move |env| {
        (
            atom(env, &a1),
            atom(env, &a2),
            atom(env, &a3),
        )
            .encode(env)
    });
}

#[cfg(target_os = "android")]
#[no_mangle]
pub extern "C" fn dala_deliver_location(
    pid: i64,
    lat: f64,
    lon: f64,
    acc: f64,
    alt: f64,
) {
    let _ = pid;
    send_to_dispatcher_or_screen(move |env| {
        let keys = vec![
            atom(env, "lat"),
            atom(env, "lon"),
            atom(env, "accuracy"),
            atom(env, "altitude"),
        ];
        let values = vec![lat.encode(env), lon.encode(env), acc.encode(env), alt.encode(env)];
        let payload = Term::map_from_term_arrays(env, &keys, &values)
            .unwrap_or_else(|_| Term::map_new(env));
        (atom(env, "location"), payload).encode(env)
    });
}

#[cfg(target_os = "android")]
#[no_mangle]
pub extern "C" fn dala_deliver_motion(
    pid: i64,
    ax: f64,
    ay: f64,
    az: f64,
    gx: f64,
    gy: f64,
    gz: f64,
    ts: i64,
) {
    let _ = pid;
    send_to_dispatcher_or_screen(move |env| {
        let keys = vec![
            atom(env, "accel_x"),
            atom(env, "accel_y"),
            atom(env, "accel_z"),
            atom(env, "gyro_x"),
            atom(env, "gyro_y"),
            atom(env, "gyro_z"),
            atom(env, "timestamp"),
        ];
        let values = vec![
            ax.encode(env),
            ay.encode(env),
            az.encode(env),
            gx.encode(env),
            gy.encode(env),
            gz.encode(env),
            ts.encode(env),
        ];
        let payload = Term::map_from_term_arrays(env, &keys, &values)
            .unwrap_or_else(|_| Term::map_new(env));
        (atom(env, "motion"), payload).encode(env)
    });
}

#[cfg(target_os = "android")]
#[no_mangle]
pub extern "C" fn dala_deliver_file_result(
    pid: i64,
    event: *const c_char,
    sub: *const c_char,
    json_items: *const c_char,
) {
    let event = c_string(event);
    let sub = c_string(sub);
    let json = c_string(json_items);
    let _ = pid;
    send_to_screen(move |env| {
        (
            atom(env, "dala_file_result"),
            event.as_str(),
            sub.as_str(),
            json.as_str(),
        )
            .encode(env)
    });
}

#[cfg(target_os = "android")]
#[no_mangle]
pub extern "C" fn dala_deliver_push_token(pid: i64, token: *const c_char) {
    let token = c_string(token);
    let _ = pid;
    send_to_dispatcher_or_screen(move |env| {
        (
            atom(env, "push_token"),
            atom(env, "android"),
            token.as_str(),
        )
            .encode(env)
    });
}

#[cfg(target_os = "android")]
#[no_mangle]
pub extern "C" fn dala_deliver_notification(pid: i64, json: *const c_char) {
    let json = c_string(json);
    let _ = pid;
    send_to_dispatcher_or_screen(move |env| {
        parse_json_term(env, &json)
    });
}

#[cfg(target_os = "android")]
#[no_mangle]
pub extern "C" fn dala_deliver_webview_message(pid: i64, json: *const c_char) {
    let json = c_string(json);
    let _ = pid;
    send_to_screen(move |env| {
        (
            atom(env, "webview"),
            atom(env, "message"),
            parse_json_term(env, &json),
        )
            .encode(env)
    });
}

#[cfg(target_os = "android")]
#[no_mangle]
pub extern "C" fn dala_deliver_webview_blocked(pid: i64, url: *const c_char) {
    let url = c_string(url);
    let _ = pid;
    send_to_screen(move |env| {
        (
            atom(env, "webview"),
            atom(env, "blocked"),
            url.as_str(),
        )
            .encode(env)
    });
}

#[cfg(target_os = "android")]
#[no_mangle]
pub extern "C" fn dala_notify_color_scheme(scheme: *const c_char) {
    dala_send_color_scheme_changed(scheme);
}

#[cfg(target_os = "android")]
#[no_mangle]
pub extern "C" fn dala_ui_cache_class(env: *mut std::ffi::c_void, bridge_class: *const c_char) {
    let name = c_string(bridge_class);
    if !name.is_empty() {
        crate::android::set_bridge_class(&name);
        crate::android::cache_bridge_class(env, &name);
    }
}


#[cfg(test)]
mod tests {
    use super::*;
    use crate::common::clear_event_dispatcher_internal;
    use crate::protocol_generated::{EVENT_CHANGE, EVENT_TAP};

    #[test]
    fn invalid_event_kinds_and_missing_dispatcher_drop_safely() {
        clear_event_dispatcher_internal();
        assert!(!dispatch_ui_event(1, EVENT_TAP, UiEventPayload::Void));
        assert!(!dispatch_ui_event(1, 250, UiEventPayload::Void));
        assert!(!dispatch_ui_event(1, EVENT_CHANGE, UiEventPayload::String("x".into())));
    }

    #[test]
    fn typed_senders_and_component_events_are_safe_without_registration() {
        clear_event_dispatcher_internal();
        dala_ui_event_void(1, EVENT_TAP);
        dala_ui_event_string(1, EVENT_CHANGE, b"hello\0".as_ptr() as *const c_char);
        dala_ui_event_bool(1, EVENT_CHANGE, 1);
        dala_ui_event_double(1, EVENT_CHANGE, 1.5);
        dala_ui_event_json(1, EVENT_TAP, b"{not json\0".as_ptr() as *const c_char);
        dala_ui_component_event(9999, b"event\0".as_ptr() as *const c_char, b"{}\0".as_ptr() as *const c_char);
    }

    #[test]
    fn concurrent_dispatch_drops_safely_without_panics() {
        use std::sync::Arc;
        clear_event_dispatcher_internal();
        let payload = Arc::new(());
        let handles: Vec<_> = (0..8)
            .map(|i| {
                let _keep = Arc::clone(&payload);
                std::thread::spawn(move || {
                    for n in 0..200u64 {
                        let _ = dispatch_ui_event(
                            i * 1000 + n,
                            EVENT_TAP,
                            UiEventPayload::Void,
                        );
                    }
                })
            })
            .collect();
        for handle in handles {
            assert!(handle.join().is_ok());
        }
    }
}

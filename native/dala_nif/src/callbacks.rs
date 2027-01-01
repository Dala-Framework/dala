// Safe native-to-BEAM callback delivery.
//
// Native threads never retain a BEAM Env/Term pointer across NIF calls.
// They store the dispatcher's LocalPid and build each message in a fresh
// Rustler OwnedEnv, which is cleared immediately after delivery.

use crate::atom;
use rustler::env::OwnedEnv;
use rustler::types::LocalPid;
use rustler::{Encoder, Env, Term};
use std::sync::Mutex;

lazy_static::lazy_static! {
    static ref DISPATCHER: Mutex<Option<LocalPid>> = Mutex::new(None);
}

#[allow(dead_code)]
pub enum CallbackMessage {
    WebviewEvalResult(String),
    BluetoothDeviceFound {
        identifier: String,
        name: String,
        rssi: i32,
        advertisement: String,
    },
    BluetoothConnected(String),
    BluetoothConnectFailed {
        identifier: String,
        error: String,
    },
    BluetoothDisconnected(String),
    BackgroundExpired(u64),
    BackgroundFailed {
        lease_id: u64,
        reason: String,
    },
}

pub fn set_dispatcher(pid: LocalPid) {
    if let Ok(mut guard) = DISPATCHER.lock() {
        *guard = Some(pid);
    }
}

pub fn dispatcher() -> Option<LocalPid> {
    DISPATCHER.lock().ok().and_then(|guard| *guard)
}

#[cfg(any(target_os = "ios", target_os = "android"))]
pub fn deliver(message: CallbackMessage) {
    let pid = match dispatcher() {
        Some(pid) => pid,
        None => return,
    };
    deliver_to_pid(pid, message);
}

#[allow(dead_code)]
pub fn deliver_to_pid(pid: LocalPid, message: CallbackMessage) {
    let mut env = OwnedEnv::new();
    let _ = env.send_and_clear(&pid, |env| encode_message(env, &message));
}

#[allow(dead_code)]
fn message_map<'a>(env: Env<'a>, pairs: Vec<(Term<'a>, Term<'a>)>) -> Term<'a> {
    let keys: Vec<Term<'a>> = pairs.iter().map(|(key, _)| *key).collect();
    let values: Vec<Term<'a>> = pairs.iter().map(|(_, value)| *value).collect();

    Term::map_from_term_arrays(env, &keys, &values).unwrap_or_else(|_| Term::map_new(env))
}

#[allow(dead_code)]
fn encode_message<'a>(env: Env<'a>, message: &CallbackMessage) -> Term<'a> {
    match message {
        CallbackMessage::WebviewEvalResult(json) => {
            (atom(env, "webview"), atom(env, "eval_result"), json.clone()).encode(env)
        }
        CallbackMessage::BluetoothDeviceFound {
            identifier,
            name,
            rssi,
            advertisement,
        } => {
            let payload = message_map(
                env,
                vec![
                    (atom(env, "id"), identifier.clone().encode(env)),
                    (atom(env, "name"), name.clone().encode(env)),
                    (atom(env, "rssi"), (*rssi as i64).encode(env)),
                    (
                        atom(env, "advertisement"),
                        advertisement.clone().encode(env),
                    ),
                ],
            );

            (atom(env, "bluetooth"), atom(env, "device_found"), payload).encode(env)
        }
        CallbackMessage::BluetoothConnected(identifier) => {
            let payload = message_map(env, vec![(atom(env, "id"), identifier.clone().encode(env))]);

            (
                atom(env, "bluetooth"),
                atom(env, "device_connected"),
                payload,
            )
                .encode(env)
        }
        CallbackMessage::BluetoothConnectFailed { identifier, error } => {
            let payload = message_map(
                env,
                vec![
                    (atom(env, "id"), identifier.clone().encode(env)),
                    (atom(env, "error"), error.clone().encode(env)),
                ],
            );

            (atom(env, "bluetooth"), atom(env, "connect_failed"), payload).encode(env)
        }
        CallbackMessage::BluetoothDisconnected(identifier) => {
            let payload = message_map(env, vec![(atom(env, "id"), identifier.clone().encode(env))]);

            (
                atom(env, "bluetooth"),
                atom(env, "device_disconnected"),
                payload,
            )
                .encode(env)
        }
        CallbackMessage::BackgroundExpired(lease_id) => {
            (
                atom(env, "background"),
                atom(env, "expired"),
                (*lease_id as u64).encode(env),
            )
                .encode(env)
        }
        CallbackMessage::BackgroundFailed { lease_id, reason } => {
            (
                atom(env, "background"),
                atom(env, "failed"),
                (*lease_id as u64).encode(env),
                reason.as_str().encode(env),
            )
                .encode(env)
        }
    }
}

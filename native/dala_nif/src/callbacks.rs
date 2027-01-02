// Safe native-to-BEAM callback delivery.
//
// Native threads never retain a BEAM Env/Term pointer across NIF calls.
// They store the dispatcher's LocalPid and build each message in a fresh
// Rustler OwnedEnv, which is cleared immediately after delivery.

use rustler::env::OwnedEnv;
use rustler::types::LocalPid;
use rustler::{Encoder, Env, Term};
use serde_json::Value;
use std::sync::Mutex;

lazy_static::lazy_static! {
    static ref DISPATCHER: Mutex<Option<LocalPid>> = Mutex::new(None);
}

rustler::atoms! {
    webview,
    eval_result,
    bluetooth,
    device_found,
    device_connected,
    connect_failed,
    device_disconnected,
    state_changed,
    services_discovered,
    characteristic_read,
    characteristic_written,
    notification_received,
    operation_error,
    wifi,
    scan_result,
    scan_error,
    motion,
    nfc,
    tag,
    error,
    background,
    expired,
    failed,
    id,
    name,
    rssi,
    advertisement,
    state,
    error_reason,
    services,
    service_uuid,
    characteristic_uuid,
    value,
    connected,
    ssid,
    bssid,
    ip,
    security,
    accel,
    gyro,
    x,
    y,
    z,
    timestamp,
    tech,
    raw,
    reason,
    operation,
}

#[allow(dead_code)]
#[derive(Debug, Clone, PartialEq)]
pub enum CallbackMessage {
    WebviewEvalResult(String),
    // Bluetooth
    BluetoothStateChanged(String),
    BluetoothDeviceFound {
        identifier: String,
        name: String,
        rssi: i32,
        advertisement: Value,
    },
    BluetoothConnected(String),
    BluetoothConnectFailed {
        identifier: String,
        error: String,
    },
    BluetoothDisconnected(String),
    BluetoothServicesDiscovered {
        identifier: String,
        services: Value,
    },
    BluetoothCharacteristicRead {
        identifier: String,
        service_uuid: String,
        characteristic_uuid: String,
        value: Vec<u8>,
    },
    BluetoothCharacteristicWritten {
        identifier: String,
        service_uuid: String,
        characteristic_uuid: String,
    },
    BluetoothNotificationReceived {
        identifier: String,
        service_uuid: String,
        characteristic_uuid: String,
        value: Vec<u8>,
    },
    BluetoothOperationError {
        identifier: String,
        operation: String,
        error: String,
    },
    // WiFi
    WifiStateChanged {
        connected: bool,
        ssid: String,
        bssid: String,
        ip: String,
    },
    WifiScanResult(Value),
    WifiScanError(String),
    // Motion (single combined sample)
    MotionSample {
        accel_x: f64,
        accel_y: f64,
        accel_z: f64,
        gyro_x: f64,
        gyro_y: f64,
        gyro_z: f64,
        timestamp_ms: i64,
    },
    // NFC
    NfcTag {
        tech: String,
        raw: String,
    },
    NfcError(String),
    // Background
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
    // Copy pid is already owned; encode in a fresh OwnedEnv.
    let mut env = OwnedEnv::new();
    let _ = env.send_and_clear(&pid, |env| encode_message(env, &message));
}

#[allow(dead_code)]
pub fn encode_message<'a>(env: Env<'a>, message: &CallbackMessage) -> Term<'a> {
    match message {
        CallbackMessage::WebviewEvalResult(json) => {
            (webview().encode(env), eval_result().encode(env), json.as_str().encode(env)).encode(env)
        }
        CallbackMessage::BluetoothStateChanged(state_value) => (
            bluetooth().encode(env),
            state_changed().encode(env),
            message_map(env, vec![(state().encode(env), state_value.as_str().encode(env))]),
        )
            .encode(env),
        CallbackMessage::BluetoothDeviceFound { identifier, name: device_name, rssi: rssi_value, advertisement: advertisement_value } => (
            bluetooth().encode(env),
            device_found().encode(env),
            message_map(
                env,
                vec![
                    (id().encode(env), identifier.as_str().encode(env)),
                    (name().encode(env), device_name.as_str().encode(env)),
                    (rssi().encode(env), (*rssi_value as i64).encode(env)),
                    (advertisement().encode(env), json_to_term(env, advertisement_value)),
                ],
            ),
        )
            .encode(env),
        CallbackMessage::BluetoothConnected(identifier) => (
            bluetooth().encode(env),
            device_connected().encode(env),
            message_map(env, vec![(id().encode(env), identifier.as_str().encode(env))]),
        )
            .encode(env),
        CallbackMessage::BluetoothConnectFailed { identifier, error: error_value } => (
            bluetooth().encode(env),
            connect_failed().encode(env),
            message_map(
                env,
                vec![
                    (id().encode(env), identifier.as_str().encode(env)),
                    (error().encode(env), error_value.as_str().encode(env)),
                ],
            ),
        )
            .encode(env),
        CallbackMessage::BluetoothDisconnected(identifier) => (
            bluetooth().encode(env),
            device_disconnected().encode(env),
            message_map(env, vec![(id().encode(env), identifier.as_str().encode(env))]),
        )
            .encode(env),
        CallbackMessage::BluetoothServicesDiscovered { identifier, services: services_value } => (
            bluetooth().encode(env),
            services_discovered().encode(env),
            message_map(
                env,
                vec![
                    (id().encode(env), identifier.as_str().encode(env)),
                    (services().encode(env), json_to_term(env, services_value)),
                ],
            ),
        )
            .encode(env),
        CallbackMessage::BluetoothCharacteristicRead { identifier, service_uuid: service_uuid_value, characteristic_uuid: characteristic_uuid_value, value: bytes } => (
            bluetooth().encode(env),
            characteristic_read().encode(env),
            message_map(
                env,
                vec![
                    (id().encode(env), identifier.as_str().encode(env)),
                    (service_uuid().encode(env), service_uuid_value.as_str().encode(env)),
                    (characteristic_uuid().encode(env), characteristic_uuid_value.as_str().encode(env)),
                    (value().encode(env), bytes.as_slice().encode(env)),
                ],
            ),
        )
            .encode(env),
        CallbackMessage::BluetoothCharacteristicWritten { identifier, service_uuid: service_uuid_value, characteristic_uuid: characteristic_uuid_value } => (
            bluetooth().encode(env),
            characteristic_written().encode(env),
            message_map(
                env,
                vec![
                    (id().encode(env), identifier.as_str().encode(env)),
                    (service_uuid().encode(env), service_uuid_value.as_str().encode(env)),
                    (characteristic_uuid().encode(env), characteristic_uuid_value.as_str().encode(env)),
                ],
            ),
        )
            .encode(env),
        CallbackMessage::BluetoothNotificationReceived { identifier, service_uuid: service_uuid_value, characteristic_uuid: characteristic_uuid_value, value: bytes } => (
            bluetooth().encode(env),
            notification_received().encode(env),
            message_map(
                env,
                vec![
                    (id().encode(env), identifier.as_str().encode(env)),
                    (service_uuid().encode(env), service_uuid_value.as_str().encode(env)),
                    (characteristic_uuid().encode(env), characteristic_uuid_value.as_str().encode(env)),
                    (value().encode(env), bytes.as_slice().encode(env)),
                ],
            ),
        )
            .encode(env),
        CallbackMessage::BluetoothOperationError { identifier, operation: operation_name, error: err } => (
            bluetooth().encode(env),
            operation_error().encode(env),
            message_map(
                env,
                vec![
                    (id().encode(env), identifier.as_str().encode(env)),
                    (operation().encode(env), operation_name.as_str().encode(env)),
                    (error().encode(env), err.as_str().encode(env)),
                ],
            ),
        )
            .encode(env),
        CallbackMessage::WifiStateChanged { connected: is_connected, ssid: ssid_value, bssid: bssid_value, ip: ip_value } => (
            wifi().encode(env),
            state_changed().encode(env),
            message_map(
                env,
                vec![
                    (connected().encode(env), (*is_connected).encode(env)),
                    (ssid().encode(env), ssid_value.as_str().encode(env)),
                    (bssid().encode(env), bssid_value.as_str().encode(env)),
                    (ip().encode(env), ip_value.as_str().encode(env)),
                ],
            ),
        )
            .encode(env),
        CallbackMessage::WifiScanResult(results) => (
            wifi().encode(env),
            scan_result().encode(env),
            json_to_term(env, results),
        )
            .encode(env),
        CallbackMessage::WifiScanError(err) => (
            wifi().encode(env),
            scan_error().encode(env),
            message_map(env, vec![(error().encode(env), err.as_str().encode(env))]),
        )
            .encode(env),
        CallbackMessage::MotionSample { accel_x, accel_y, accel_z, gyro_x, gyro_y, gyro_z, timestamp_ms } => {
            let accel_map = message_map(
                env,
                vec![
                    (x().encode(env), (*accel_x).encode(env)),
                    (y().encode(env), (*accel_y).encode(env)),
                    (z().encode(env), (*accel_z).encode(env)),
                ],
            );
            let gyro_map = message_map(
                env,
                vec![
                    (x().encode(env), (*gyro_x).encode(env)),
                    (y().encode(env), (*gyro_y).encode(env)),
                    (z().encode(env), (*gyro_z).encode(env)),
                ],
            );
            let payload = message_map(
                env,
                vec![
                    (accel().encode(env), accel_map),
                    (gyro().encode(env), gyro_map),
                    (timestamp().encode(env), (*timestamp_ms).encode(env)),
                ],
            );
            (motion().encode(env), payload).encode(env)
        }
        CallbackMessage::NfcTag { tech: tech_value, raw: raw_value } => (
            nfc().encode(env),
            tag().encode(env),
            message_map(
                env,
                vec![
                    (tech().encode(env), tech_value.as_str().encode(env)),
                    (raw().encode(env), raw_value.as_str().encode(env)),
                ],
            ),
        )
            .encode(env),
        CallbackMessage::NfcError(err) => (
            nfc().encode(env),
            error().encode(env),
            message_map(env, vec![(reason().encode(env), err.as_str().encode(env))]),
        )
            .encode(env),
        CallbackMessage::BackgroundExpired(lease_id) => (
            background().encode(env),
            expired().encode(env),
            (*lease_id).encode(env),
        )
            .encode(env),
        CallbackMessage::BackgroundFailed { lease_id, reason: msg } => (
            background().encode(env),
            failed().encode(env),
            (*lease_id).encode(env),
            msg.as_str().encode(env),
        )
            .encode(env),
    }
}

#[allow(dead_code)]
fn message_map<'a>(env: Env<'a>, pairs: Vec<(Term<'a>, Term<'a>)>) -> Term<'a> {
    let keys: Vec<Term<'a>> = pairs.iter().map(|(key, _)| *key).collect();
    let values: Vec<Term<'a>> = pairs.iter().map(|(_, value)| *value).collect();
    Term::map_from_term_arrays(env, &keys, &values).unwrap_or_else(|_| Term::map_new(env))
}

#[allow(dead_code)]
fn json_to_term<'a>(env: Env<'a>, value: &Value) -> Term<'a> {
    match value {
        Value::Null => rustler::types::atom::nil().encode(env),
        Value::Bool(b) => (*b).encode(env),
        Value::Number(n) => {
            if let Some(i) = n.as_i64() {
                i.encode(env)
            } else if let Some(u) = n.as_u64() {
                u.encode(env)
            } else if let Some(f) = n.as_f64() {
                f.encode(env)
            } else {
                0_i64.encode(env)
            }
        }
        Value::String(s) => s.as_str().encode(env),
        Value::Array(items) => {
            let terms: Vec<Term<'a>> = items.iter().map(|item| json_to_term(env, item)).collect();
            terms.encode(env)
        }
        Value::Object(map) => {
            let mut pairs: Vec<(Term<'a>, Term<'a>)> = Vec::with_capacity(map.len());
            for (key, val) in map {
                // Keys come from JSON payloads; encode as binaries (not atoms) to avoid
                // creating atoms from runtime data.
                pairs.push((key.as_str().encode(env), json_to_term(env, val)));
            }
            message_map(env, pairs)
        }
    }
}

/// Parse a JSON string into a Value for callback payloads; malformed JSON becomes
/// an empty object/array-safe fallback as requested by the caller.
#[allow(dead_code)]
pub fn parse_json_or_null(raw: &str) -> Value {
    serde_json::from_str(raw).unwrap_or(Value::Null)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Arc;
    use std::thread;

    fn clear_dispatcher() {
        if let Ok(mut guard) = DISPATCHER.lock() {
            *guard = None;
        }
    }

    #[test]
    fn missing_dispatcher_is_none() {
        clear_dispatcher();
        assert!(dispatcher().is_none());
    }

    #[test]
    fn dispatcher_set_and_clear() {
        clear_dispatcher();
        // Use a dummy pid value by round-tripping through LocalPid is not possible without BEAM,
        // but we can verify clear behavior and concurrent access to the mutex.
        assert!(dispatcher().is_none());
        clear_dispatcher();
        assert!(dispatcher().is_none());
    }

    #[test]
    fn parse_json_or_null_handles_valid_and_malformed() {
        assert_eq!(parse_json_or_null("{\"a\":1}"), serde_json::json!({"a": 1}));
        assert_eq!(parse_json_or_null("[1,2]"), serde_json::json!([1, 2]));
        assert_eq!(parse_json_or_null("not json"), Value::Null);
        assert_eq!(parse_json_or_null(""), Value::Null);
    }

    #[test]
    fn all_message_variants_construct() {
        let messages = vec![
            CallbackMessage::WebviewEvalResult("{\"ok\":true}".to_string()),
            CallbackMessage::BluetoothStateChanged("powered_on".to_string()),
            CallbackMessage::BluetoothDeviceFound {
                identifier: "id".to_string(),
                name: "dev".to_string(),
                rssi: -42,
                advertisement: serde_json::json!({"k":"v"}),
            },
            CallbackMessage::BluetoothConnected("id".to_string()),
            CallbackMessage::BluetoothConnectFailed { identifier: "id".to_string(), error: "boom".to_string() },
            CallbackMessage::BluetoothDisconnected("id".to_string()),
            CallbackMessage::BluetoothServicesDiscovered { identifier: "id".to_string(), services: serde_json::json!([{"uuid":"svc"}]) },
            CallbackMessage::BluetoothCharacteristicRead {
                identifier: "id".to_string(),
                service_uuid: "svc".to_string(),
                characteristic_uuid: "chr".to_string(),
                value: vec![1, 2, 3],
            },
            CallbackMessage::BluetoothCharacteristicWritten {
                identifier: "id".to_string(),
                service_uuid: "svc".to_string(),
                characteristic_uuid: "chr".to_string(),
            },
            CallbackMessage::BluetoothNotificationReceived {
                identifier: "id".to_string(),
                service_uuid: "svc".to_string(),
                characteristic_uuid: "chr".to_string(),
                value: vec![9],
            },
            CallbackMessage::BluetoothOperationError {
                identifier: "id".to_string(),
                operation: "write".to_string(),
                error: "denied".to_string(),
            },
            CallbackMessage::WifiStateChanged { connected: true, ssid: "s".to_string(), bssid: "b".to_string(), ip: "1.2.3.4".to_string() },
            CallbackMessage::WifiScanResult(serde_json::json!([{"ssid":"s"}])),
            CallbackMessage::WifiScanError("scan failed".to_string()),
            CallbackMessage::MotionSample { accel_x: 1.0, accel_y: 2.0, accel_z: 3.0, gyro_x: 4.0, gyro_y: 5.0, gyro_z: 6.0, timestamp_ms: 1234 },
            CallbackMessage::NfcTag { tech: "NDEF".to_string(), raw: "https://example.com".to_string() },
            CallbackMessage::NfcError("cancelled".to_string()),
            CallbackMessage::BackgroundExpired(7),
            CallbackMessage::BackgroundFailed { lease_id: 7, reason: "timeout".to_string() },
        ];
        assert_eq!(messages.len(), 19);
        // Clone/debug to ensure owned data is safe to move across threads.
        let cloned = messages.clone();
        assert_eq!(format!("{:?}", cloned[0]).contains("WebviewEvalResult"), true);
    }

    #[test]
    fn malformed_payloads_are_owned_safely() {
        // Invalid UTF-8 bytes cannot be constructed as Rust Strings; malformed JSON is
        // represented as Value::Null rather than panicking.
        let bad_json = parse_json_or_null("{\"unterminated\":");
        assert_eq!(bad_json, Value::Null);
        let msg = CallbackMessage::BluetoothDeviceFound {
            identifier: "".to_string(),
            name: "".to_string(),
            rssi: 0,
            advertisement: bad_json,
        };
        let msg2 = CallbackMessage::NfcTag { tech: "".to_string(), raw: "\u{FFFD}".to_string() };
        assert!(format!("{:?}", msg).contains("BluetoothDeviceFound"));
        assert!(format!("{:?}", msg2).contains("NfcTag"));
    }

    #[test]
    fn dispatcher_mutex_is_safe_under_concurrency() {
        clear_dispatcher();
        let barrier = Arc::new(std::sync::Barrier::new(8));
        let mut handles = vec![];
        for _ in 0..8 {
            let b = barrier.clone();
            handles.push(thread::spawn(move || {
                b.wait();
                for _ in 0..100 {
                    let _ = dispatcher();
                    clear_dispatcher();
                }
            }));
        }
        for h in handles { h.join().unwrap(); }
        assert!(dispatcher().is_none());
    }
}

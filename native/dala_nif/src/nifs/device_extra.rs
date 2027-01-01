// Hand-written NIF wrappers for device/settings/storage/blob APIs that
// were declared in Elixir but never had Rust implementations.

use crate::callbacks;
use crate::{atom, ok};
use rustler::{Binary, Encoder, Env, NifResult, Term};
use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Mutex;

lazy_static::lazy_static! {
    static ref BLOBS: Mutex<HashMap<u64, Vec<u8>>> = Mutex::new(HashMap::new());
    static ref NEXT_BLOB_ID: AtomicU64 = AtomicU64::new(1);
}

fn store_blob(bytes: Vec<u8>) -> u64 {
    let id = NEXT_BLOB_ID.fetch_add(1, Ordering::Relaxed);
    if let Ok(mut blobs) = BLOBS.lock() {
        blobs.insert(id, bytes);
    }
    id
}

fn get_blob(id: u64) -> Option<Vec<u8>> {
    BLOBS.lock().ok().and_then(|blobs| blobs.get(&id).cloned())
}

fn release_blob(id: u64) -> bool {
    BLOBS
        .lock()
        .map(|mut blobs| blobs.remove(&id).is_some())
        .unwrap_or(false)
}

fn decode_blob_id(term: Term<'_>) -> Option<u64> {
    term.decode::<u64>().ok()
}

fn base64_encode(bytes: &[u8]) -> String {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);

    for chunk in bytes.chunks(3) {
        let b0 = chunk[0] as u32;
        let b1 = if chunk.len() > 1 { chunk[1] as u32 } else { 0 };
        let b2 = if chunk.len() > 2 { chunk[2] as u32 } else { 0 };
        let triple = (b0 << 16) | (b1 << 8) | b2;

        out.push(TABLE[((triple >> 18) & 0x3F) as usize] as char);
        out.push(TABLE[((triple >> 12) & 0x3F) as usize] as char);

        if chunk.len() > 1 {
            out.push(TABLE[((triple >> 6) & 0x3F) as usize] as char);
        } else {
            out.push('=');
        }

        if chunk.len() > 2 {
            out.push(TABLE[(triple & 0x3F) as usize] as char);
        } else {
            out.push('=');
        }
    }

    out
}

#[rustler::nif(schedule = "DirtyCpu")]
fn check_permission<'a>(env: Env<'a>, _cap: Term<'a>) -> NifResult<Term<'a>> {
    let _cap_str: String = _cap.decode()?;
    // No native permission provider is wired yet; report denied deterministically.
    Ok(atom(env, "false"))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn device_set_dispatcher<'a>(env: Env<'a>, pid: Term<'a>) -> NifResult<Term<'a>> {
    let local_pid: rustler::types::LocalPid = pid.decode()?;
    callbacks::set_dispatcher(local_pid);

    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn device_battery_state<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok((atom(env, "unknown"), -1i64).encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn device_thermal_state<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok(atom(env, "nominal"))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn device_low_power_mode<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok(atom(env, "false"))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn device_foreground<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok(atom(env, "false"))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn device_os_version<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok("unknown".encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn device_model<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok("unknown".encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn prefers_reduced_motion<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok(atom(env, "false"))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn color_scheme<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok(atom(env, "light"))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn background_acquire<'a>(
    env: Env<'a>,
    name: Term<'a>,
    title: Term<'a>,
    body: Term<'a>,
    owner_pid: Term<'a>,
) -> NifResult<Term<'a>> {
    let name: String = name.decode()?;
    let title: String = title.decode()?;
    let body: String = body.decode()?;
    let owner: rustler::types::LocalPid = owner_pid.decode()?;

    match crate::background::acquire(&name, &title, &body, owner) {
        Ok((id, mode)) => Ok((atom(env, "ok"), id, atom(env, mode.as_atom())).encode(env)),
        Err(reason) => Ok((atom(env, "error"), atom(env, reason)).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn background_release<'a>(env: Env<'a>, lease_id: Term<'a>) -> NifResult<Term<'a>> {
    let lease_id: u64 = lease_id.decode()?;
    crate::background::release(lease_id);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn settings_get<'a>(env: Env<'a>, key: Term<'a>) -> NifResult<Term<'a>> {
    let _key: String = key.decode()?;
    Ok(atom(env, "nil"))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn settings_set<'a>(env: Env<'a>, key: Term<'a>, _value: Term<'a>) -> NifResult<Term<'a>> {
    let _key: String = key.decode()?;
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn settings_watch<'a>(env: Env<'a>, key: Term<'a>) -> NifResult<Term<'a>> {
    let _key: String = key.decode()?;
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn blob_create<'a>(env: Env<'a>, data: Binary<'a>, _type: Term<'a>) -> NifResult<Term<'a>> {
    let id = store_blob(data.as_slice().to_vec());
    Ok(id.encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn blob_slice<'a>(
    env: Env<'a>,
    blob_ref: Term<'a>,
    start_pos: Term<'a>,
    end_pos: Term<'a>,
) -> NifResult<Term<'a>> {
    let id = match decode_blob_id(blob_ref) {
        Some(id) => id,
        None => return Ok(atom(env, "nil")),
    };
    let start = match start_pos.decode::<i64>() {
        Ok(value) => value,
        Err(_) => return Ok(atom(env, "nil")),
    };
    let end = match end_pos.decode::<i64>() {
        Ok(value) => value,
        Err(_) => return Ok(atom(env, "nil")),
    };

    let blob = match get_blob(id) {
        Some(blob) => blob,
        None => return Ok(atom(env, "nil")),
    };

    if start < 0 || end < start || end as usize > blob.len() {
        return Ok(atom(env, "nil"));
    }

    let sliced = blob[start as usize..end as usize].to_vec();
    let new_id = store_blob(sliced);
    Ok(new_id.encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn blob_to_base64<'a>(env: Env<'a>, blob_ref: Term<'a>) -> NifResult<Term<'a>> {
    let id = match decode_blob_id(blob_ref) {
        Some(id) => id,
        None => return Ok(atom(env, "nil")),
    };

    match get_blob(id) {
        Some(blob) => Ok(base64_encode(&blob).encode(env)),
        None => Ok(atom(env, "nil")),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn blob_to_file<'a>(env: Env<'a>, blob_ref: Term<'a>, path: Term<'a>) -> NifResult<Term<'a>> {
    let id = match decode_blob_id(blob_ref) {
        Some(id) => id,
        None => return Ok((atom(env, "error"), atom(env, "invalid_blob")).encode(env)),
    };
    let path: String = path.decode()?;

    let blob = match get_blob(id) {
        Some(blob) => blob,
        None => return Ok((atom(env, "error"), atom(env, "invalid_blob")).encode(env)),
    };

    match std::fs::write(&path, blob) {
        Ok(()) => Ok((atom(env, "ok"), path).encode(env)),
        Err(_) => Ok((atom(env, "error"), atom(env, "io_error")).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn blob_release<'a>(env: Env<'a>, blob_ref: Term<'a>) -> NifResult<Term<'a>> {
    let id = match decode_blob_id(blob_ref) {
        Some(id) => id,
        None => return Ok((atom(env, "error"), atom(env, "invalid_blob")).encode(env)),
    };

    if release_blob(id) {
        ok(env)
    } else {
        Ok((atom(env, "error"), atom(env, "invalid_blob")).encode(env))
    }
}

// Restored NIF wrappers (see native/dala_nif/src/nifs/mod.rs).
#![allow(clippy::too_many_arguments)]

use crate::common::*;
use crate::{atom, ok, term_or_error};
use rustler::{Encoder, Env, NifResult, Term};

fn unsupported<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok((atom(env, "error"), atom(env, "not_supported")).encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn request_permission<'a>(env: Env<'a>, _cap: Term<'a>) -> NifResult<Term<'a>> {
    let _cap_str: String = _cap.decode()?;
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn biometric_authenticate<'a>(env: Env<'a>, _reason: Term<'a>) -> NifResult<Term<'a>> {
    let _r: String = _reason.decode()?;
    platform_biometric_authenticate(&_r);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn location_get_once<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let result = platform_location_get_once(env);
    term_or_error(env, result)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn location_start<'a>(env: Env<'a>, _accuracy: Term<'a>) -> NifResult<Term<'a>> {
    let _a: String = _accuracy.decode()?;
    platform_location_start(&_a);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn location_stop<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    platform_location_stop();
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn scanner_scan<'a>(env: Env<'a>, _formats_json: Term<'a>) -> NifResult<Term<'a>> {
    let _j: String = _formats_json.decode()?;
    platform_scanner_scan(&_j);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn notify_schedule<'a>(env: Env<'a>, _opts_json: Term<'a>) -> NifResult<Term<'a>> {
    let _j: String = _opts_json.decode()?;
    platform_notify_schedule(&_j);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn notify_cancel<'a>(env: Env<'a>, _id: Term<'a>) -> NifResult<Term<'a>> {
    let _i: String = _id.decode()?;
    platform_notify_cancel(&_i);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn notify_register_push<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    platform_notify_register_push();
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn take_launch_notification<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let result = platform_take_launch_notification(env);
    term_or_error(env, result)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn storage_dir<'a>(env: Env<'a>, _location: Term<'a>) -> NifResult<Term<'a>> {
    let _l: String = _location.decode()?;
    let result = platform_storage_dir(env, &_l);
    term_or_error(env, result)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn storage_save_to_photo_library<'a>(
    env: Env<'a>,
    _path: Term<'a>,
    _caller: Term<'a>,
) -> NifResult<Term<'a>> {
    let _p: String = _path.decode()?;
    match platform_storage_save_to_photo_library(&_p) {
        Ok(()) => ok(env),
        Err(_reason) => unsupported(env),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn storage_save_to_media_store<'a>(
    env: Env<'a>,
    _path: Term<'a>,
    _type: Term<'a>,
    _caller: Term<'a>,
) -> NifResult<Term<'a>> {
    let _p: String = _path.decode()?;
    let _t: String = _type.decode()?;
    match platform_storage_save_to_media_store(&_p, &_t) {
        Ok(()) => ok(env),
        Err(_reason) => unsupported(env),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn storage_external_files_dir<'a>(env: Env<'a>, _type: Term<'a>) -> NifResult<Term<'a>> {
    let _t: String = _type.decode()?;
    let result = platform_storage_external_files_dir(env, &_t);
    term_or_error(env, result)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn linking_open_url<'a>(env: Env<'a>, url: Term<'a>) -> NifResult<Term<'a>> {
    let s: String = url.decode()?;
    platform_linking_open_url(&s);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn linking_can_open<'a>(env: Env<'a>, _url: Term<'a>) -> NifResult<Term<'a>> {
    let result = platform_linking_can_open(env);
    Ok(result)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn linking_initial_url<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let result = platform_linking_initial_url(env);
    Ok(result)
}

// Restored NIF wrappers (see native/dala_nif/src/nifs/mod.rs).
#![allow(clippy::too_many_arguments)]

use crate::common::*;
use crate::{atom, ok};
use rustler::{Encoder, Env, NifResult, Term};

#[rustler::nif(schedule = "DirtyCpu")]
fn camera_capture_photo<'a>(env: Env<'a>, _quality: Term<'a>) -> NifResult<Term<'a>> {
    let _q: String = _quality.decode()?;
    platform_camera_capture_photo(&_q);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn camera_capture_video<'a>(env: Env<'a>, _max_duration: Term<'a>) -> NifResult<Term<'a>> {
    let _d: String = _max_duration.decode()?;
    platform_camera_capture_video(&_d);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn camera_start_preview<'a>(env: Env<'a>, _opts_json: Term<'a>) -> NifResult<Term<'a>> {
    let _j: String = _opts_json.decode()?;
    platform_camera_start_preview(&_j);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn camera_stop_preview<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    platform_camera_stop_preview();
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn photos_pick<'a>(env: Env<'a>, _max: Term<'a>, _types: Term<'a>) -> NifResult<Term<'a>> {
    let _m: i64 = _max.decode()?;
    let _t: String = _types.decode()?;
    platform_photos_pick(_m as usize, &_t);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn files_pick<'a>(
    env: Env<'a>,
    _mime_types: Term<'a>,
    _caller: Term<'a>,
) -> NifResult<Term<'a>> {
    let _m: String = _mime_types.decode()?;
    match platform_files_pick(&_m) {
        Ok(()) => ok(env),
        Err(_reason) => Ok((atom(env, "error"), atom(env, "not_supported")).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn audio_start_recording<'a>(env: Env<'a>, _opts_json: Term<'a>) -> NifResult<Term<'a>> {
    let _j: String = _opts_json.decode()?;
    platform_audio_start_recording(&_j);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn audio_stop_recording<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    platform_audio_stop_recording();
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn audio_play<'a>(env: Env<'a>, _path: Term<'a>, _opts_json: Term<'a>) -> NifResult<Term<'a>> {
    let _p: String = _path.decode()?;
    let _j: String = _opts_json.decode()?;
    platform_audio_play(&_p, &_j);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn audio_stop_playback<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    platform_audio_stop_playback();
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn audio_set_volume<'a>(env: Env<'a>, _volume: Term<'a>) -> NifResult<Term<'a>> {
    let _v: f64 = _volume.decode()?;
    platform_audio_set_volume(_v);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn alert_show<'a>(
    env: Env<'a>,
    _title: Term<'a>,
    _message: Term<'a>,
    _buttons_json: Term<'a>,
) -> NifResult<Term<'a>> {
    let _t: String = _title.decode()?;
    let _m: String = _message.decode()?;
    let _b: String = _buttons_json.decode()?;
    platform_alert_show(&_t, &_m, &_b);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn action_sheet_show<'a>(
    env: Env<'a>,
    _title: Term<'a>,
    _buttons_json: Term<'a>,
) -> NifResult<Term<'a>> {
    let _t: String = _title.decode()?;
    let _b: String = _buttons_json.decode()?;
    platform_action_sheet_show(&_t, &_b);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn toast_show<'a>(env: Env<'a>, _message: Term<'a>, _duration: Term<'a>) -> NifResult<Term<'a>> {
    let _m: String = _message.decode()?;
    let _d: String = _duration.decode()?;
    platform_toast_show(&_m, &_d);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn webview_eval_js<'a>(env: Env<'a>, _code: Term<'a>) -> NifResult<Term<'a>> {
    let _c: String = _code.decode()?;
    platform_webview_eval_js(&_c);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn webview_post_message<'a>(env: Env<'a>, _json: Term<'a>) -> NifResult<Term<'a>> {
    let _j: String = _json.decode()?;
    platform_webview_post_message(&_j);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn webview_can_go_back<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let result = platform_webview_can_go_back();
    let atom_name = if result { "true" } else { "false" };
    Ok(atom(env, atom_name))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn webview_go_back<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    platform_webview_go_back();
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn webview_screenshot<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    Ok(atom(env, "not_implemented"))
}

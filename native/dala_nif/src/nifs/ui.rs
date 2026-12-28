// Restored NIF wrappers (see native/dala_nif/src/nifs/mod.rs).
#![allow(clippy::too_many_arguments)]

use crate::common::*;
use crate::{ok, term_or_error};
use rustler::{Encoder, Env, NifResult, Term};

#[rustler::nif(schedule = "DirtyCpu")]
fn register_component<'a>(env: Env<'a>, pid: Term<'a>) -> NifResult<Term<'a>> {
    let handle = crate::ffi::register_component_target(pid)?;
    Ok((handle as i64).encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn deregister_component<'a>(env: Env<'a>, _handle: Term<'a>) -> NifResult<Term<'a>> {
    let _h: i64 = _handle.decode()?;
    deregister_component_internal(_h as i32);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn ui_tree<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let result = platform_ui_tree(env);
    term_or_error(env, result)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn ui_debug<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let result = platform_ui_debug(env);
    term_or_error(env, result)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn tap<'a>(env: Env<'a>, _label: Term<'a>) -> NifResult<Term<'a>> {
    let _l: String = _label.decode()?;
    platform_tap(&_l);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn tap_xy<'a>(env: Env<'a>, _x: Term<'a>, _y: Term<'a>) -> NifResult<Term<'a>> {
    let _xv: f64 = _x.decode()?;
    let _yv: f64 = _y.decode()?;
    platform_tap_xy(_xv, _yv);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn type_text<'a>(env: Env<'a>, _text: Term<'a>) -> NifResult<Term<'a>> {
    let _t: String = _text.decode()?;
    platform_type_text(&_t);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn delete_backward<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    platform_delete_backward();
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn key_press<'a>(env: Env<'a>, _key: Term<'a>) -> NifResult<Term<'a>> {
    let _k: String = _key.decode()?;
    platform_key_press(&_k);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn clear_text<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    platform_clear_text();
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn long_press_xy<'a>(
    env: Env<'a>,
    _x: Term<'a>,
    _y: Term<'a>,
    _ms: Term<'a>,
) -> NifResult<Term<'a>> {
    let _xv: f64 = _x.decode()?;
    let _yv: f64 = _y.decode()?;
    let _msv: u64 = _ms.decode()?;
    platform_long_press_xy(_xv, _yv, _msv);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn swipe_xy<'a>(
    env: Env<'a>,
    _x1: Term<'a>,
    _y1: Term<'a>,
    _x2: Term<'a>,
    _y2: Term<'a>,
) -> NifResult<Term<'a>> {
    let _x1v: f64 = _x1.decode()?;
    let _y1v: f64 = _y1.decode()?;
    let _x2v: f64 = _x2.decode()?;
    let _y2v: f64 = _y2.decode()?;
    platform_swipe_xy(_x1v, _y1v, _x2v, _y2v);
    ok(env)
}

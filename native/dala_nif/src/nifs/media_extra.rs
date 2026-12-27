// Hand-written NIF wrappers for media runtime GPU/view placeholders.

use crate::{atom, ok};
use rustler::{Encoder, Env, NifResult, Term};
use std::sync::atomic::{AtomicU64, Ordering};

lazy_static::lazy_static! {
    static ref NEXT_MEDIA_ID: AtomicU64 = AtomicU64::new(1);
}

#[rustler::nif(schedule = "DirtyCpu")]
fn texture_create<'a>(
    env: Env<'a>,
    _width: Term<'a>,
    _height: Term<'a>,
    _format: Term<'a>,
) -> NifResult<Term<'a>> {
    let id = NEXT_MEDIA_ID.fetch_add(1, Ordering::Relaxed);
    Ok((atom(env, "ok"), id).encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn texture_destroy<'a>(env: Env<'a>, _texture_id: Term<'a>) -> NifResult<Term<'a>> {
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn video_init_decoder<'a>(env: Env<'a>, source: Term<'a>) -> NifResult<Term<'a>> {
    let _source: String = source.decode()?;
    let id = NEXT_MEDIA_ID.fetch_add(1, Ordering::Relaxed);
    Ok((atom(env, "ok"), id).encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn video_release_decoder<'a>(env: Env<'a>, _reference: Term<'a>) -> NifResult<Term<'a>> {
    ok(env)
}

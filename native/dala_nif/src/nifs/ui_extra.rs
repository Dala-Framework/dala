// Hand-written accessibility/test-harness NIF wrappers with deterministic
// host/platform fallbacks.

use crate::atom;
use rustler::{Encoder, Env, NifResult, Term};

#[rustler::nif(schedule = "DirtyCpu")]
fn ax_action<'a>(env: Env<'a>, _match: Term<'a>, _action: Term<'a>) -> NifResult<Term<'a>> {
    Ok((atom(env, "error"), atom(env, "not_supported")).encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn ax_action_at_xy<'a>(
    env: Env<'a>,
    x: Term<'a>,
    y: Term<'a>,
    _action: Term<'a>,
) -> NifResult<Term<'a>> {
    let _x: f64 = x.decode().unwrap_or(0.0);
    let _y: f64 = y.decode().unwrap_or(0.0);
    Ok((atom(env, "error"), atom(env, "not_supported")).encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn screen_info<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let inner_keys = vec![
        atom(env, "top"),
        atom(env, "bottom"),
        atom(env, "left"),
        atom(env, "right"),
    ];
    let inner_values = vec![
        0.0f64.encode(env),
        0.0f64.encode(env),
        0.0f64.encode(env),
        0.0f64.encode(env),
    ];
    let safe_area = Term::map_from_term_arrays(env, &inner_keys, &inner_values)?;

    let keys = vec![
        atom(env, "width"),
        atom(env, "height"),
        atom(env, "scale"),
        atom(env, "safe_area"),
    ];
    let values = vec![
        0.0f64.encode(env),
        0.0f64.encode(env),
        1.0f64.encode(env),
        safe_area,
    ];

    Term::map_from_term_arrays(env, &keys, &values)
}

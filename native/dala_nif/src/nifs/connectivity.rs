// Restored NIF wrappers (see native/dala_nif/src/nifs/mod.rs).
#![allow(clippy::too_many_arguments)]

use crate::common::*;
use crate::{atom, ok};
use rustler::{Binary, Encoder, Env, NifResult, Term};

#[rustler::nif(schedule = "DirtyCpu")]
fn bluetooth_state<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    #[cfg(target_os = "android")]
    {
        // On Android, we need JNIEnv - use the cached JavaVM
        if let Some(mut jni_env) = crate::android::get_jni_env() {
            let state = crate::common::platform_bluetooth_state_with_env(&mut jni_env);
            return Ok(atom(env, Box::leak(state.into_boxed_str())));
        }
    }
    let state = platform_bluetooth_state();
    Ok(atom(env, state))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn bluetooth_start_scan<'a>(
    env: Env<'a>,
    services: Term<'a>,
    timeout_ms: Term<'a>,
) -> NifResult<Term<'a>> {
    let _services: Vec<String> = services.decode().unwrap_or_default();
    let _timeout: u64 = timeout_ms.decode().unwrap_or(10_000);
    #[cfg(target_os = "android")]
    {
        if let Some(mut jni_env) = crate::android::get_jni_env() {
            crate::common::platform_bluetooth_start_scan_with_env(
                &mut jni_env,
                &_services,
                _timeout,
            );
            return ok(env);
        }
    }
    platform_bluetooth_start_scan(&_services, _timeout);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn bluetooth_stop_scan<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    #[cfg(target_os = "android")]
    {
        if let Some(mut jni_env) = crate::android::get_jni_env() {
            crate::common::platform_bluetooth_stop_scan_with_env(&mut jni_env);
            return ok(env);
        }
    }
    platform_bluetooth_stop_scan();
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn bluetooth_connect<'a>(env: Env<'a>, device_id: Term<'a>) -> NifResult<Term<'a>> {
    let _id: String = device_id.decode()?;
    #[cfg(target_os = "android")]
    {
        if let Some(mut jni_env) = crate::android::get_jni_env() {
            crate::common::platform_bluetooth_connect_with_env(&mut jni_env, &_id);
            return ok(env);
        }
    }
    platform_bluetooth_connect(&_id);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn bluetooth_disconnect<'a>(env: Env<'a>, device_id: Term<'a>) -> NifResult<Term<'a>> {
    let _id: String = device_id.decode()?;
    #[cfg(target_os = "android")]
    {
        if let Some(mut jni_env) = crate::android::get_jni_env() {
            crate::common::platform_bluetooth_disconnect_with_env(&mut jni_env, &_id);
            return ok(env);
        }
    }
    platform_bluetooth_disconnect(&_id);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn bluetooth_discover_services<'a>(env: Env<'a>, device_id: Term<'a>) -> NifResult<Term<'a>> {
    let _id: String = device_id.decode()?;
    #[cfg(target_os = "android")]
    {
        if let Some(mut jni_env) = crate::android::get_jni_env() {
            crate::common::platform_bluetooth_discover_services_with_env(&mut jni_env, &_id);
            return ok(env);
        }
    }
    platform_bluetooth_discover_services(&_id);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn bluetooth_read_characteristic<'a>(
    env: Env<'a>,
    device_id: Term<'a>,
    service: Term<'a>,
    characteristic: Term<'a>,
) -> NifResult<Term<'a>> {
    let _id: String = device_id.decode()?;
    let _srv: String = service.decode()?;
    let _chr: String = characteristic.decode()?;
    #[cfg(target_os = "android")]
    {
        if let Some(mut jni_env) = crate::android::get_jni_env() {
            crate::common::platform_bluetooth_read_characteristic_with_env(
                &mut jni_env,
                &_id,
                &_srv,
                &_chr,
            );
            return ok(env);
        }
    }
    platform_bluetooth_read_characteristic(&_id, &_srv, &_chr);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn bluetooth_write_characteristic<'a>(
    env: Env<'a>,
    device_id: Term<'a>,
    service: Term<'a>,
    characteristic: Term<'a>,
    value: Term<'a>,
) -> NifResult<Term<'a>> {
    let _id: String = device_id.decode()?;
    let _srv: String = service.decode()?;
    let _chr: String = characteristic.decode()?;
    let _val: Binary = value.decode()?;
    #[cfg(target_os = "android")]
    {
        if let Some(mut jni_env) = crate::android::get_jni_env() {
            crate::common::platform_bluetooth_write_characteristic_with_env(
                &mut jni_env,
                &_id,
                &_srv,
                &_chr,
                _val.as_slice(),
            );
            return ok(env);
        }
    }
    platform_bluetooth_write_characteristic(&_id, &_srv, &_chr, _val.as_slice());
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn bluetooth_subscribe<'a>(
    env: Env<'a>,
    device_id: Term<'a>,
    service: Term<'a>,
    characteristic: Term<'a>,
) -> NifResult<Term<'a>> {
    let _id: String = device_id.decode()?;
    let _srv: String = service.decode()?;
    let _chr: String = characteristic.decode()?;
    #[cfg(target_os = "android")]
    {
        if let Some(mut jni_env) = crate::android::get_jni_env() {
            crate::common::platform_bluetooth_subscribe_with_env(&mut jni_env, &_id, &_srv, &_chr);
            return ok(env);
        }
    }
    platform_bluetooth_subscribe(&_id, &_srv, &_chr);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn bluetooth_unsubscribe<'a>(
    env: Env<'a>,
    device_id: Term<'a>,
    service: Term<'a>,
    characteristic: Term<'a>,
) -> NifResult<Term<'a>> {
    let _id: String = device_id.decode()?;
    let _srv: String = service.decode()?;
    let _chr: String = characteristic.decode()?;
    #[cfg(target_os = "android")]
    {
        if let Some(mut jni_env) = crate::android::get_jni_env() {
            crate::common::platform_bluetooth_unsubscribe_with_env(
                &mut jni_env,
                &_id,
                &_srv,
                &_chr,
            );
            return ok(env);
        }
    }
    platform_bluetooth_unsubscribe(&_id, &_srv, &_chr);
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn wifi_current_network<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    let result = platform_wifi_current_network(env);
    Ok(result)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn wifi_scan<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    match platform_wifi_scan() {
        Ok(()) => ok(env),
        Err(reason) => Ok((atom(env, "error"), atom(env, reason)).encode(env)),
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn wifi_enable<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    platform_wifi_enable();
    ok(env)
}

#[rustler::nif(schedule = "DirtyCpu")]
fn wifi_disable<'a>(env: Env<'a>) -> NifResult<Term<'a>> {
    platform_wifi_disable();
    ok(env)
}

use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Mutex;

use rustler::types::LocalPid;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[allow(dead_code)]
pub enum BackgroundMode {
    FiniteTask,
    ForegroundService,
}

impl BackgroundMode {
    pub fn as_atom(self) -> &'static str {
        match self {
            BackgroundMode::FiniteTask => "finite_task",
            BackgroundMode::ForegroundService => "foreground_service",
        }
    }
}

#[derive(Clone, Copy)]
#[allow(dead_code)]
pub struct Lease {
    pub id: u64,
    pub owner: LocalPid,
    pub mode: BackgroundMode,
    #[cfg(target_os = "ios")]
    pub task_id: u64,
}

#[allow(dead_code)]
pub struct LeaseRegistry {
    next_id: AtomicU64,
    leases: Mutex<HashMap<u64, Lease>>,
    android_active: AtomicU64,
}

static REGISTRY: std::sync::OnceLock<LeaseRegistry> = std::sync::OnceLock::new();

pub fn registry() -> &'static LeaseRegistry {
    REGISTRY.get_or_init(|| LeaseRegistry {
        next_id: AtomicU64::new(1),
        leases: Mutex::new(HashMap::new()),
        android_active: AtomicU64::new(0),
    })
}

#[allow(dead_code)]
impl LeaseRegistry {
    pub fn allocate_id(&self) -> u64 {
        self.next_id.fetch_add(1, Ordering::Relaxed)
    }

    pub fn insert(&self, lease: Lease) {
        if let Ok(mut leases) = self.leases.lock() {
            leases.insert(lease.id, lease);
        }
    }

    pub fn remove(&self, id: u64) -> Option<Lease> {
        self.leases.lock().ok().and_then(|mut leases| leases.remove(&id))
    }

    pub fn get(&self, id: u64) -> Option<Lease> {
        self.leases.lock().ok().and_then(|leases| leases.get(&id).copied())
    }

    pub fn android_increment(&self) -> u64 {
        self.android_active.fetch_add(1, Ordering::Relaxed) + 1
    }

    pub fn android_decrement(&self) -> u64 {
        loop {
            let current = self.android_active.load(Ordering::Relaxed);
            if current == 0 {
                return 0;
            }
            if self
                .android_active
                .compare_exchange(current, current - 1, Ordering::Relaxed, Ordering::Relaxed)
                .is_ok()
            {
                return current - 1;
            }
        }
    }

    pub fn android_count(&self) -> u64 {
        self.android_active.load(Ordering::Relaxed)
    }

    #[cfg(test)]
    pub fn reset_for_test(&self) {
        if let Ok(mut leases) = self.leases.lock() {
            leases.clear();
        }
        self.android_active.store(0, Ordering::Relaxed);
        // next_id intentionally not reset to keep ids unique across tests.
    }
}

#[allow(dead_code)]
pub fn send_expired(owner: LocalPid, lease_id: u64) {
    crate::callbacks::deliver_to_pid(owner, crate::callbacks::CallbackMessage::BackgroundExpired(lease_id));
}

#[allow(dead_code)]
pub fn send_failed(owner: LocalPid, lease_id: u64, reason: String) {
    crate::callbacks::deliver_to_pid(
        owner,
        crate::callbacks::CallbackMessage::BackgroundFailed { lease_id, reason },
    );
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pid() -> LocalPid {
        // LocalPid is an opaque Erlang type; tests only need Copy storage behavior.
        // SAFETY: test-only zeroed pid is never sent to a live BEAM.
        unsafe { std::mem::zeroed() }
    }

    #[test]
    fn allocate_ids_are_unique() {
        let reg = registry();
        let a = reg.allocate_id();
        let b = reg.allocate_id();
        assert_ne!(a, b);
        assert!(b > a);
    }

    #[test]
    fn insert_get_remove_isolated() {
        let reg = registry();
        let id1 = reg.allocate_id();
        let id2 = reg.allocate_id();
        reg.insert(Lease { id: id1, owner: pid(), mode: BackgroundMode::FiniteTask, #[cfg(target_os = "ios")] task_id: 1 });
        reg.insert(Lease { id: id2, owner: pid(), mode: BackgroundMode::ForegroundService, #[cfg(target_os = "ios")] task_id: 0 });
        assert!(reg.get(id1).is_some());
        assert!(reg.get(id2).is_some());
        let removed = reg.remove(id1).unwrap();
        assert_eq!(removed.id, id1);
        assert!(reg.get(id1).is_none());
        assert!(reg.get(id2).is_some());
        assert!(reg.remove(id1).is_none());
        let _ = reg.remove(id2);
    }

    #[test]
    fn android_refcount() {
        let reg = registry();
        let before = reg.android_count();
        assert_eq!(reg.android_increment(), before + 1);
        assert_eq!(reg.android_increment(), before + 2);
        assert_eq!(reg.android_decrement(), before + 1);
        assert_eq!(reg.android_decrement(), before);
        assert_eq!(reg.android_decrement(), 0);
        // restore
        while reg.android_count() > before { reg.android_decrement(); }
        while reg.android_count() < before { reg.android_increment(); }
    }
}

pub fn acquire(
    name: &str,
    title: &str,
    body: &str,
    owner: LocalPid,
) -> Result<(u64, BackgroundMode), &'static str> {
    #[cfg(target_os = "ios")]
    {
        return ios_acquire(name, owner);
    }

    #[cfg(target_os = "android")]
    {
        return android_acquire(name, title, body, owner);
    }

    #[cfg(not(any(target_os = "ios", target_os = "android")))]
    {
        let _ = (name, title, body, owner);
        Err("unsupported")
    }
}

pub fn release(lease_id: u64) {
    let Some(lease) = registry().remove(lease_id) else {
        return;
    };

    match lease.mode {
        BackgroundMode::FiniteTask => {
            #[cfg(target_os = "ios")]
            ios_end_task(lease.task_id);
            #[cfg(not(target_os = "ios"))]
            let _ = lease;
        }
        BackgroundMode::ForegroundService => {
            #[cfg(target_os = "android")]
            {
                let remaining = registry().android_decrement();
                if remaining == 0 {
                    let _ = crate::android::background_stop_service();
                }
            }
            #[cfg(not(target_os = "android"))]
            let _ = lease;
        }
    }
}

#[cfg(target_os = "android")]
fn android_acquire(
    name: &str,
    title: &str,
    body: &str,
    owner: LocalPid,
) -> Result<(u64, BackgroundMode), &'static str> {
    let id = registry().allocate_id();
    // Start service before registering when this is the first active lease.
    let active = registry().android_count();
    if active == 0 {
        crate::android::background_start_service(name, title, body)?;
    }

    registry().android_increment();
    registry().insert(Lease {
        id,
        owner,
        mode: BackgroundMode::ForegroundService,
    });
    Ok((id, BackgroundMode::ForegroundService))
}

#[cfg(target_os = "ios")]
fn ios_acquire(name: &str, owner: LocalPid) -> Result<(u64, BackgroundMode), &'static str> {
    let id = registry().allocate_id();
    let task_id = crate::ios::background_begin_task(name, id, owner)?;
    registry().insert(Lease {
        id,
        owner,
        mode: BackgroundMode::FiniteTask,
        task_id,
    });
    Ok((id, BackgroundMode::FiniteTask))
}

#[cfg(target_os = "ios")]
fn ios_end_task(task_id: u64) {
    crate::ios::background_end_task(task_id);
}

#[cfg(target_os = "ios")]
pub fn handle_ios_expiration(lease_id: u64) {
    let Some(lease) = registry().remove(lease_id) else {
        return;
    };
    ios_end_task(lease.task_id);
    send_expired(lease.owner, lease_id);
}

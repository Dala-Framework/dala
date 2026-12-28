// Android BEAM launcher and JNI bridge initialization.
// Static driver/NIF tables are provided by driver_tab.rs.

mod driver_tab;

use jni::objects::{JObject, JString};
use jni::JNIEnv;
use std::ffi::CStr;
use std::os::raw::{c_char, c_int, c_void};
use std::sync::Mutex;

pub use driver_tab::{driver_tab, erts_init_static_drivers, erts_static_nif_tab};

#[no_mangle]
pub static mut G_JVM: *mut c_void = std::ptr::null_mut();

static NATIVE_LIB_DIR: Mutex<String> = Mutex::new(String::new());
static FILES_DIR: Mutex<String> = Mutex::new(String::new());

const ERTS_VSN: &str = "erts-16.3";

fn log_info(msg: &str) {
    #[cfg(target_os = "android")]
    {
        android_logger::init_once(
            android_logger::Config::default()
                .with_max_level(log::LevelFilter::Info)
                .with_tag("DalaBeam"),
        );
        log::info!("{}", msg);
    }
    #[cfg(not(target_os = "android"))]
    {
        println!("[DalaBeam] {}", msg);
    }
}

macro_rules! log_info {
    ($($arg:tt)*) => { log_info(&format!($($arg)*)); };
}

#[no_mangle]
pub extern "C" fn dala_set_java_vm(vm: *mut c_void) {
    unsafe {
        G_JVM = vm;
    }
}

/// Called from JNI_OnLoad (beam_jni.c) to initialize the bridge context from
/// the current Activity: extracts filesDir and nativeLibraryDir for BEAM.
#[no_mangle]
pub extern "C" fn dala_init_bridge(env_raw: *mut c_void, activity_raw: *mut c_void) {
    unsafe {
        let mut env = match JNIEnv::from_raw(env_raw as *mut jni::sys::JNIEnv) {
            Ok(env) => env,
            Err(_) => return,
        };
        let activity = JObject::from_raw(activity_raw as jni::sys::jobject);

        let app_info = match env.call_method(
            &activity,
            "getApplicationInfo",
            "()Landroid/content/pm/ApplicationInfo;",
            &[],
        ) {
            Ok(v) => match v.l() {
                Ok(o) => o,
                Err(_) => return,
            },
            Err(_) => return,
        };

        if let Ok(v) = env.get_field(&app_info, "nativeLibraryDir", "Ljava/lang/String;") {
            if let Ok(obj) = v.l() {
                let jstr: JString = obj.into();
                let dir = env.get_string(&jstr).ok().map(|s| s.to_string_lossy().to_string());
                if let Some(dir) = dir {
                    log_info!("nativeLibraryDir = {}", dir);
                    *NATIVE_LIB_DIR.lock().unwrap() = dir;
                }
            }
        }

        let files_dir_obj = match env.call_method(&activity, "getFilesDir", "()Ljava/io/File;", &[]) {
            Ok(v) => match v.l() {
                Ok(o) => o,
                Err(_) => return,
            },
            Err(_) => return,
        };

        if let Ok(v) = env.call_method(&files_dir_obj, "getPath", "()Ljava/lang/String;", &[]) {
            if let Ok(obj) = v.l() {
                let jstr: JString = obj.into();
                let dir = env.get_string(&jstr).ok().map(|s| s.to_string_lossy().to_string());
                if let Some(dir) = dir {
                    log_info!("filesDir = {}", dir);
                    *FILES_DIR.lock().unwrap() = dir;
                }
            }
        }
    }
}

#[no_mangle]
pub extern "C" fn dala_start_beam(app_module: *const c_char) {
    if app_module.is_null() {
        return;
    }
    let module = unsafe { CStr::from_ptr(app_module).to_string_lossy().to_string() };
    if module.is_empty() {
        return;
    }
    start_beam(&module);
}

#[no_mangle]
pub extern "C" fn dala_set_startup_phase(phase: *const c_char) {
    if phase.is_null() { return; }
    let s = unsafe { CStr::from_ptr(phase).to_string_lossy().to_string() };
    log_info!("startup phase: {}", s);
}

#[no_mangle]
pub extern "C" fn dala_set_startup_error(error: *const c_char) {
    if error.is_null() { return; }
    let s = unsafe { CStr::from_ptr(error).to_string_lossy().to_string() };
    log_info!("startup error: {}", s);
}

fn start_beam(app_module: &str) {
    let files_dir = FILES_DIR.lock().unwrap().clone();
    let native_lib_dir = NATIVE_LIB_DIR.lock().unwrap().clone();
    if files_dir.is_empty() {
        log_info!("start_beam: ERROR - filesDir not initialized");
        return;
    }

    let otp_root = format!("{}/otp", files_dir);
    let bindir = format!("{}/{}/bin", otp_root, ERTS_VSN);
    let beams_dir = format!("{}/{}", otp_root, app_module);
    let elixir_dir = format!("{}/lib/elixir/ebin", otp_root);
    let logger_dir = format!("{}/lib/logger/ebin", otp_root);
    let eex_dir = format!("{}/lib/eex/ebin", otp_root);
    let crash_dump = format!("{}/erl_crash.dump", files_dir);

    std::env::set_var("BINDIR", &bindir);
    std::env::set_var("ROOTDIR", &otp_root);
    std::env::set_var("PROGNAME", "erl");
    std::env::set_var("EMU", "beam");
    std::env::set_var("HOME", &files_dir);
    std::env::set_var("DALA_DATA_DIR", &files_dir);
    std::env::set_var("DALA_BEAMS_DIR", &beams_dir);
    std::env::set_var("ERL_CRASH_DUMP", &crash_dump);
    std::env::set_var("ERL_CRASH_DUMP_SECONDS", "30");

    let eval_expr = format!("{}:start().", app_module);
    let flags_path = format!("{}/dala_beam_flags", beams_dir);
    let runtime_flags: Vec<String> = match std::fs::read_to_string(&flags_path) {
        Ok(contents) => contents.split_whitespace().map(|s| s.to_string()).collect(),
        Err(_) => vec![],
    };

    let flags: Vec<String> = if !runtime_flags.is_empty() {
        runtime_flags
    } else {
        let scheduler_config = std::env::var("DALA_BEAM_SCHEDULERS").unwrap_or_else(|_| "4:1".to_string());
        let sdcpu_config = std::env::var("DALA_BEAM_SDCPU").unwrap_or_else(|_| "4:1".to_string());
        vec![
            "-S".into(), scheduler_config,
            "-SDcpu".into(), sdcpu_config,
            "-SDio".into(), "1".into(),
            "-A".into(), "1".into(),
            "-sbwt".into(), "none".into(),
            "-sbwtdcpu".into(), "none".into(),
            "-sbwtdio".into(), "none".into(),
        ]
    };

    let boot_path = format!("{}/releases/29/start_clean", otp_root);
    let mut args: Vec<String> = vec!["beam".to_string()];
    args.extend(flags);
    args.extend([
        "--".into(), "-root".into(), otp_root.clone(),
        "-bindir".into(), bindir,
        "-progname".into(), "erl".into(),
        "--".into(), "-noshell".into(), "-noinput".into(),
        "-boot".into(), boot_path,
        "-pa".into(), elixir_dir,
        "-pa".into(), logger_dir,
        "-pa".into(), eex_dir,
        "-pa".into(), beams_dir.clone(),
        "-eval".into(), eval_expr,
    ]);

    if !native_lib_dir.is_empty() {
        let exes = [
            ("erl_child_setup", "liberl_child_setup.so"),
            ("inet_gethost", "libinet_gethost.so"),
            ("epmd", "libepmd.so"),
        ];
        for (exe, lib) in exes {
            let bin_path = format!("{}/{}/bin/{}", otp_root, ERTS_VSN, exe);
            let lib_path = format!("{}/{}", native_lib_dir, lib);
            let _ = std::fs::remove_file(&bin_path);
            if std::os::unix::fs::symlink(&lib_path, &bin_path).is_ok() {
                log_info!("start_beam: symlinked {} -> {}", exe, lib_path);
            }
        }
    }

    // Redirect BEAM stdout/stderr to a log file in the app data dir so
    // Elixir Logger output and NIF diagnostics are inspectable on device.
    {
        use std::os::unix::io::IntoRawFd;
        let log_path = format!("{}/beam_stdout.log", files_dir);
        if let Ok(log_fd) = std::fs::File::create(&log_path) {
            let fd = log_fd.into_raw_fd();
            unsafe {
                libc::dup2(fd, libc::STDOUT_FILENO);
                libc::dup2(fd, libc::STDERR_FILENO);
                libc::close(fd);
            }
        }
    }

    std::thread::sleep(std::time::Duration::from_millis(100));
    log_info!("start_beam: launching BEAM with {} args", args.len());

    let c_args: Vec<std::ffi::CString> = args.iter().map(|s| std::ffi::CString::new(s.as_str()).unwrap()).collect();
    let mut c_argv: Vec<*mut c_char> = c_args.iter().map(|s| s.as_ptr() as *mut c_char).collect();
    extern "C" { fn erl_start(argc: c_int, argv: *mut *mut c_char); }
    unsafe { erl_start(c_argv.len() as c_int, c_argv.as_mut_ptr()); }
}


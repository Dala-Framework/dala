use std::ffi::CString;
use std::os::raw::c_char;
use std::path::Path;

/// Pure argv builder: returns CStrings and exact argc (excludes null terminator).
pub fn build_argv(args: &[String]) -> Result<(Vec<CString>, usize), String> {
    if args.is_empty() {
        return Err("argv must not be empty".to_string());
    }
    let mut c_args = Vec::with_capacity(args.len());
    for (idx, arg) in args.iter().enumerate() {
        let c = CString::new(arg.as_str()).map_err(|_| format!("argv[{idx}] contains NUL"))?;
        c_args.push(c);
    }
    let argc = c_args.len();
    Ok((c_args, argc))
}

/// Build null-terminated argv pointer vector for erl_start.
pub fn argv_ptrs(args: &[CString]) -> Vec<*const c_char> {
    let mut ptrs: Vec<*const c_char> = args.iter().map(|a| a.as_ptr()).collect();
    ptrs.push(std::ptr::null());
    ptrs
}

/// Validate required launcher paths exist.
pub fn validate_required_paths(paths: &[(&str, &str)]) -> Result<(), String> {
    for (label, path) in paths {
        if path.trim().is_empty() {
            return Err(format!("{label} path is empty"));
        }
        if !Path::new(path).exists() {
            return Err(format!("{label} path missing: {path}"));
        }
    }
    Ok(())
}

/// Choose runtime flags: runtime file flags override defaults when non-empty.
pub fn choose_flags(runtime_flags: &[String], default_flags: &[String]) -> Vec<String> {
    if runtime_flags.is_empty() {
        default_flags.to_vec()
    } else {
        runtime_flags.to_vec()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn build_argv_has_exact_argc_and_no_nul() {
        let args = vec!["beam".to_string(), "--".to_string(), "-eval".to_string(), "ok".to_string()];
        let (c_args, argc) = build_argv(&args).unwrap();
        assert_eq!(argc, 4);
        assert_eq!(c_args.len(), 4);
        assert_eq!(c_args[0].to_str().unwrap(), "beam");
        let ptrs = argv_ptrs(&c_args);
        assert_eq!(ptrs.len(), 5);
        assert!(ptrs.last().unwrap().is_null());
    }

    #[test]
    fn build_argv_rejects_nul_and_empty() {
        assert!(build_argv(&[]).is_err());
        let bad = vec!["be\0am".to_string()];
        let err = build_argv(&bad).unwrap_err();
        assert!(err.contains("NUL"));
    }

    #[test]
    fn validate_required_paths_reports_missing() {
        let err = validate_required_paths(&[("otp", "/definitely/missing/path")]).unwrap_err();
        assert!(err.contains("otp path missing"));
        let err = validate_required_paths(&[("otp", " ")]).unwrap_err();
        assert!(err.contains("empty"));
    }

    #[test]
    fn choose_flags_prefers_runtime() {
        let runtime = vec!["-S".to_string(), "1:1".to_string()];
        let defaults = vec!["-S".to_string(), "4:1".to_string()];
        assert_eq!(choose_flags(&runtime, &defaults), runtime);
        assert_eq!(choose_flags(&[], &defaults), defaults);
    }

    #[test]
    fn symlink_action_is_safe_and_idempotent() {
        let dir = std::env::temp_dir().join(format!("dala_symlink_test_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let target = dir.join("target");
        std::fs::write(&target, "x").unwrap();
        let alias = dir.join("alias");

        // missing -> create
        assert_eq!(symlink_action(&alias, &target).unwrap(), true);
        std::os::unix::fs::symlink(&target, &alias).unwrap();
        // same symlink -> no-op
        assert_eq!(symlink_action(&alias, &target).unwrap(), false);

        // regular file at alias path -> error
        let file_alias = dir.join("file");
        std::fs::write(&file_alias, "not a symlink").unwrap();
        let err = symlink_action(&file_alias, &target).unwrap_err();
        assert!(err.contains("not a symlink"));

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn validate_bridge_inputs_checks_required_values() {
        assert!(super::validate_bridge_inputs(true, true, "/data").is_ok());
        assert!(super::validate_bridge_inputs(false, true, "/data").is_err());
        assert!(super::validate_bridge_inputs(true, false, "/data").is_err());
        assert!(super::validate_bridge_inputs(true, true, "").is_err());
    }
}

/// Decide whether an alias path may be created/replaced.
/// Returns Ok(true) if symlink should be created, Ok(false) if already correct, Err if unsafe.
pub fn symlink_action(alias: &Path, target: &Path) -> Result<bool, String> {
    match std::fs::symlink_metadata(alias) {
        Ok(meta) => {
            if meta.file_type().is_symlink() {
                match std::fs::read_link(alias) {
                    Ok(existing) if existing == target => Ok(false),
                    Ok(existing) => Err(format!(
                        "alias {} points to {}, refusing to replace unexpectedly",
                        alias.display(),
                        existing.display()
                    )),
                    Err(e) => Err(format!("cannot read alias {}: {e}", alias.display())),
                }
            } else {
                Err(format!(
                    "alias path {} exists and is not a symlink; refusing to delete",
                    alias.display()
                ))
            }
        }
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(true),
        Err(e) => Err(format!("cannot inspect alias {}: {e}", alias.display())),
    }
}

pub fn validate_bridge_inputs(has_jvm: bool, has_activity: bool, files_dir: &str) -> Result<(), String> {
    if !has_jvm { return Err("JavaVM is null".to_string()); }
    if !has_activity { return Err("activity is null".to_string()); }
    if files_dir.trim().is_empty() { return Err("files_dir is empty".to_string()); }
    Ok(())
}

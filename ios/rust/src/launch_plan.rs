use std::ffi::CString;

/// Build argv C strings and return exact argc (excludes null terminator).
pub fn build_argv(args: &[String]) -> Result<Vec<CString>, String> {
    if args.is_empty() {
        return Err("argv must not be empty".to_string());
    }
    let mut out = Vec::with_capacity(args.len());
    for (idx, arg) in args.iter().enumerate() {
        out.push(CString::new(arg.as_str()).map_err(|_| format!("argv[{idx}] contains NUL"))?);
    }
    Ok(out)
}

pub fn argv_ptrs(args: &[CString]) -> Vec<*const i8> {
    let mut ptrs: Vec<*const i8> = args.iter().map(|s| s.as_ptr()).collect();
    ptrs.push(std::ptr::null());
    ptrs
}

pub fn validate_module_name(name: &str) -> Result<(), String> {
    if name.is_empty() { return Err("module name is empty".to_string()); }
    if name.contains('\0') { return Err("module name contains NUL".to_string()); }
    if !name.chars().all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '.') {
        return Err(format!("invalid module name: {name}"));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn argv_has_null_terminator_and_exact_argc() {
        let args = vec!["beam".to_string(), "--".to_string(), "-eval".to_string(), "ok".to_string()];
        let c = build_argv(&args).unwrap();
        let ptrs = argv_ptrs(&c);
        assert_eq!(c.len(), 4); // argc
        assert_eq!(ptrs.len(), 5);
        assert!(ptrs[4].is_null());
    }

    #[test]
    fn argv_rejects_empty_and_nul() {
        assert!(build_argv(&[]).is_err());
        let err = build_argv(&["a\0b".to_string()]).unwrap_err();
        assert!(err.contains("NUL"));
    }

    #[test]
    fn module_name_validation() {
        assert!(validate_module_name("DalaDemo").is_ok());
        assert!(validate_module_name("My_App2").is_ok());
        assert!(validate_module_name("").is_err());
        assert!(validate_module_name("bad-name").is_err());
    }
}

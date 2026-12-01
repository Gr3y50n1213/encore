//! The room left where the downloads are kept.

/// The bytes this user can still write on the disk holding `path` (a folder that
/// exists). `None` when the system doesn't say.
pub fn free_bytes(path: &str) -> Option<u64> {
    system(path)
}

#[cfg(target_os = "windows")]
fn system(path: &str) -> Option<u64> {
    use windows_sys::Win32::Storage::FileSystem::GetDiskFreeSpaceExW;

    let wide: Vec<u16> = path.encode_utf16().chain(Some(0)).collect();
    let mut free = 0u64;
    // SAFETY: `wide` ends in a zero and outlives the call, `free` is a u64 to write
    // to, and the other two figures aren't asked for.
    let ok = unsafe {
        GetDiskFreeSpaceExW(
            wide.as_ptr(),
            &mut free,
            std::ptr::null_mut(),
            std::ptr::null_mut(),
        )
    };
    (ok != 0).then_some(free)
}

#[cfg(target_os = "linux")]
fn system(path: &str) -> Option<u64> {
    let name = std::ffi::CString::new(path).ok()?;
    let mut found = std::mem::MaybeUninit::<libc::statvfs>::uninit();
    // SAFETY: `name` is a C string and `found` is room for the answer.
    if unsafe { libc::statvfs(name.as_ptr(), found.as_mut_ptr()) } != 0 {
        return None;
    }
    // SAFETY: statvfs returned 0, so it filled the whole struct.
    let found = unsafe { found.assume_init() };
    // Both are u64 on 64-bit Linux; `from` keeps other targets building.
    #[allow(clippy::useless_conversion)]
    let (blocks, size) = (u64::from(found.f_bavail), u64::from(found.f_frsize));
    Some(blocks.saturating_mul(size))
}

#[cfg(not(any(target_os = "windows", target_os = "linux")))]
fn system(_path: &str) -> Option<u64> {
    None
}

#[cfg(test)]
mod tests {
    #[test]
    fn says_how_much_room_a_folder_has() {
        let here = std::env::temp_dir();
        let found = super::free_bytes(here.to_str().unwrap_or("."));
        if cfg!(any(target_os = "windows", target_os = "linux")) {
            assert!(found.is_some_and(|bytes| bytes > 0));
        }
        assert_eq!(super::free_bytes("/no/such/folder/anywhere"), None);
    }
}

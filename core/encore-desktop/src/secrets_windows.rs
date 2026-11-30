//! Windows Credential Manager: one generic credential per key, kept on this computer
//! only (never roamed). A credential holds at most 2,560 bytes, so a longer token
//! (Plex keeps a server's addresses in it) goes on in `<target>#1`, `#2`...
//! The first byte of the first part says how many parts follow it.

use std::ptr;

use windows_sys::Win32::Foundation::{ERROR_NOT_FOUND, FILETIME, GetLastError};
use windows_sys::Win32::Security::Credentials::{
    CRED_PERSIST_LOCAL_MACHINE, CRED_TYPE_GENERIC, CREDENTIALW, CredDeleteW, CredFree, CredReadW,
    CredWriteW,
};

use crate::DesktopError;

/// Under the system's limit (`CRED_MAX_CREDENTIAL_BLOB_SIZE`, 2,560).
const PART: usize = 2400;

fn wide(text: &str) -> Vec<u16> {
    text.encode_utf16().chain(std::iter::once(0)).collect()
}

fn target(service: &str, key: &str, part: usize) -> Vec<u16> {
    if part == 0 {
        wide(&format!("{service}/{key}"))
    } else {
        wide(&format!("{service}/{key}#{part}"))
    }
}

fn failed(what: &str, code: u32) -> DesktopError {
    DesktopError::Failed(format!(
        "Windows Credential Manager couldn't {what} the sign-in (error {code})"
    ))
}

fn write_one(mut name: Vec<u16>, blob: &mut [u8]) -> Result<(), DesktopError> {
    let mut user = wide("Encore");
    let credential = CREDENTIALW {
        Flags: 0,
        Type: CRED_TYPE_GENERIC,
        TargetName: name.as_mut_ptr(),
        Comment: ptr::null_mut(),
        LastWritten: FILETIME {
            dwLowDateTime: 0,
            dwHighDateTime: 0,
        },
        CredentialBlobSize: blob.len() as u32,
        CredentialBlob: blob.as_mut_ptr(),
        Persist: CRED_PERSIST_LOCAL_MACHINE,
        AttributeCount: 0,
        Attributes: ptr::null_mut(),
        TargetAlias: ptr::null_mut(),
        UserName: user.as_mut_ptr(),
    };
    // SAFETY: every pointer in `credential` points into a buffer that lives past the
    // call, and the sizes are theirs.
    if unsafe { CredWriteW(&credential, 0) } == 0 {
        // SAFETY: reads the calling thread's last error.
        return Err(failed("keep", unsafe { GetLastError() }));
    }
    Ok(())
}

fn read_one(name: &[u16]) -> Result<Option<Vec<u8>>, DesktopError> {
    let mut found: *mut CREDENTIALW = ptr::null_mut();
    // SAFETY: `name` ends in a zero and `found` receives a pointer that is freed below.
    if unsafe { CredReadW(name.as_ptr(), CRED_TYPE_GENERIC, 0, &mut found) } == 0 {
        // SAFETY: reads the calling thread's last error.
        let code = unsafe { GetLastError() };
        return if code == ERROR_NOT_FOUND {
            Ok(None)
        } else {
            Err(failed("read", code))
        };
    }
    // SAFETY: the call succeeded, so `found` is a credential whose blob has the size
    // it says (a null blob only with size 0). It is copied and then freed once.
    let blob = unsafe {
        let credential = &*found;
        let blob = if credential.CredentialBlobSize == 0 {
            Vec::new()
        } else {
            std::slice::from_raw_parts(
                credential.CredentialBlob,
                credential.CredentialBlobSize as usize,
            )
            .to_vec()
        };
        CredFree(found as *const _);
        blob
    };
    Ok(Some(blob))
}

fn delete_one(name: &[u16]) -> Result<(), DesktopError> {
    // SAFETY: `name` ends in a zero.
    if unsafe { CredDeleteW(name.as_ptr(), CRED_TYPE_GENERIC, 0) } == 0 {
        // SAFETY: reads the calling thread's last error.
        let code = unsafe { GetLastError() };
        if code != ERROR_NOT_FOUND {
            return Err(failed("remove", code));
        }
    }
    Ok(())
}

pub(super) fn write(service: &str, key: &str, secret: &str) -> Result<(), DesktopError> {
    // Nothing of a longer token before it stays behind.
    delete(service, key)?;
    let parts: Vec<&[u8]> = secret.as_bytes().chunks(PART).collect();
    let more = u8::try_from(parts.len().saturating_sub(1))
        .map_err(|_| DesktopError::Failed("That sign-in is too long to keep".into()))?;
    // The later parts first: the first part, written last, makes the entry whole.
    for (i, part) in parts.iter().enumerate().skip(1) {
        write_one(target(service, key, i), &mut part.to_vec())?;
    }
    let mut first = vec![more];
    first.extend_from_slice(parts.first().copied().unwrap_or_default());
    write_one(target(service, key, 0), &mut first)
}

pub(super) fn read(service: &str, key: &str) -> Result<Option<String>, DesktopError> {
    let Some(first) = read_one(&target(service, key, 0))? else {
        return Ok(None);
    };
    let Some((&more, start)) = first.split_first() else {
        return Ok(None);
    };
    let mut all = start.to_vec();
    for i in 1..=usize::from(more) {
        match read_one(&target(service, key, i))? {
            Some(part) => all.extend_from_slice(&part),
            None => return Ok(None),
        }
    }
    String::from_utf8(all)
        .map(Some)
        .map_err(|_| DesktopError::Failed("The kept sign-in can't be read".into()))
}

pub(super) fn delete(service: &str, key: &str) -> Result<(), DesktopError> {
    let more = read_one(&target(service, key, 0))?
        .and_then(|first| first.first().copied())
        .unwrap_or(0);
    delete_one(&target(service, key, 0))?;
    for i in 1..=usize::from(more) {
        delete_one(&target(service, key, i))?;
    }
    Ok(())
}

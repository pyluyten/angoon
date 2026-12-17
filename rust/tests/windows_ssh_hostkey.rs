#![cfg(windows)]

use std::{ffi::CString, ptr};

#[test]
fn windows_backend_accepts_ed25519_hostkey_preference() {
    unsafe {
        let session = libssh2_sys::libssh2_session_init_ex(None, None, None, ptr::null_mut());
        assert!(!session.is_null());

        let algorithm = CString::new("ssh-ed25519").unwrap();
        let result = libssh2_sys::libssh2_session_method_pref(
            session,
            libssh2_sys::LIBSSH2_METHOD_HOSTKEY,
            algorithm.as_ptr(),
        );
        libssh2_sys::libssh2_session_free(session);

        assert_eq!(result, 0);
    }
}

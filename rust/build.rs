use std::{env, process::Command};

fn main() {
    if env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("android") {
        return;
    }

    // Rust links without Clang's default runtime. Native dependencies on
    // ARM64 use outlined atomics supplied by the NDK's compiler-rt archive.
    if env::var("CARGO_CFG_TARGET_ARCH").as_deref() == Ok("aarch64") {
        let compiler = "CC_aarch64_linux_android";
        println!("cargo:rerun-if-env-changed={compiler}");
        let output = Command::new(env::var_os(compiler).expect("Missing Android NDK compiler"))
            .arg("--print-libgcc-file-name")
            .output()
            .expect("Cannot query the Android NDK runtime");
        assert!(output.status.success(), "Cannot locate compiler-rt");
        let archive = String::from_utf8(output.stdout).unwrap();
        println!("cargo:rustc-link-arg-cdylib={}", archive.trim());
    }
    // Catch unresolved symbols at build time instead of during dlopen.
    println!("cargo:rustc-link-arg-cdylib=-Wl,-z,defs");
}

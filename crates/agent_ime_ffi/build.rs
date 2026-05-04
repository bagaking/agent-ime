use std::process::Command;

fn main() {
    println!("cargo:rerun-if-changed=native/rime_bridge.cc");
    println!("cargo:rerun-if-changed=native/rime_bridge.h");

    let include_dir = pkg_config_value("--cflags-only-I", "rime")
        .and_then(|value| value.strip_prefix("-I").map(ToOwned::to_owned))
        .unwrap_or_else(|| "/opt/homebrew/include".to_string());
    let lib_dir = pkg_config_value("--libs-only-L", "rime")
        .and_then(|value| value.strip_prefix("-L").map(ToOwned::to_owned))
        .unwrap_or_else(|| "/opt/homebrew/lib".to_string());

    cc::Build::new()
        .cpp(true)
        .std("c++17")
        .include(include_dir)
        .file("native/rime_bridge.cc")
        .compile("agent_ime_rime_bridge");

    println!("cargo:rustc-link-search=native={lib_dir}");
    println!("cargo:rustc-link-lib=dylib=rime");
    println!("cargo:rustc-link-arg=-Wl,-rpath,{lib_dir}");
}

fn pkg_config_value(flag: &str, package: &str) -> Option<String> {
    let output = Command::new("pkg-config")
        .arg(flag)
        .arg(package)
        .output()
        .ok()?;

    if !output.status.success() {
        return None;
    }

    String::from_utf8(output.stdout)
        .ok()
        .and_then(|value| value.split_whitespace().next().map(ToOwned::to_owned))
}

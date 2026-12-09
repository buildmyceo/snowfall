#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

#[cfg(windows)]
fn main() {
    snowfall_win_core::win32_app::run_windows_app();
}

#[cfg(not(windows))]
fn main() {
    println!("Snowfall for Windows must be built and run on Windows (`cargo build --release`).");
    println!("Run `cargo test` here on macOS/Linux to verify the shared Windows physics & renderer core.");
}

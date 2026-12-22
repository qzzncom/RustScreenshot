//! The portable NSH console and its platform entry point.
pub use jieping_editor::*;

mod console;
#[cfg(target_os = "macos")]
mod mac;
mod strings;

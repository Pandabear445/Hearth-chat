//! The Rust core as the Dart app sees it.
//!
//! - `api`: functions the app calls through flutter_rust_bridge (Dart bindings generated into app/lib/src/rust).
//!   Plain data in and out (strings, bytes, small structs) so a move to plain `dart:ffi` stays cheap.
//! - `keys`: the key manager (milestone M2), written for flutter_rust_bridge but not yet in `api`: its Dart bindings
//!   are generated when it moves there (needs the Flutter toolchain; see hearth/docs/NATIVE-APPS-PLAN.md section 6).
//! - `nse`: a tiny C ABI for the iOS Notification Service Extension, which runs without Flutter in about 24 MB.

pub mod api;
mod frb_generated;
pub mod keys;
pub mod nse;

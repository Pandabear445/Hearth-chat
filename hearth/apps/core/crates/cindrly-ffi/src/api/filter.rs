//! The content (word) filter, cindrly-filter (M4 spec §6.7): wordfilter.js in Rust. Owned by package TRUST.
//!
//! SHELL phase A: final signatures with stub bodies.

use flutter_rust_bridge::frb;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FilterAction {
    None,
    Hide,
    Blur,
}

/// What the filter says about one message: the action and which list matched ("me" or a server id).
#[derive(Debug, Clone)]
pub struct FilterVerdict {
    pub action: FilterAction,
    pub by: Option<String>,
}

/// wordfilter.js check over the reader's enabled lists (JSON as wordfilter-app.js keeps them).
#[frb(sync)]
pub fn filter_check(lists_json: String, text: String) -> Result<FilterVerdict, String> {
    let _ = (lists_json, text);
    Ok(FilterVerdict { action: FilterAction::None, by: None })
}

/// wordfilter.js validateEntry: Err with the web's sentence when an entry can't be added.
#[frb(sync)]
pub fn filter_validate_entry(entry: String) -> Result<(), String> {
    let _ = entry;
    Err("not built yet".into())
}

/// Seals the own list with the vault key (cindrly-crypto vault, x1), as wordfilter-app.js.
#[frb(sync)]
pub fn filter_seal(vault_key: Vec<u8>, lists_json: String) -> Result<String, String> {
    let _ = (vault_key, lists_json);
    Err("not built yet".into())
}

#[frb(sync)]
pub fn filter_unseal(vault_key: Vec<u8>, sealed: String) -> Result<String, String> {
    let _ = (vault_key, sealed);
    Err("not built yet".into())
}

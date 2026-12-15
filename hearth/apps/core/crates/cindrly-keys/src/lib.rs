//! Cindrly's key manager: the web client's trust policy (hearth/public/js/secure.js, and the pin stores in e2ee.js
//! it decides with) as a pure state machine. Every decision is listed, with its secure.js lines, in POLICY.md.
//!
//! - [`pins`]: trust on first use, key-change warnings, safety-number verification, which keys vouch for what, the
//!   post-quantum pins, and the rules for one offered group key.
//! - [`records`]: the server's records of people, merged as secure.js merges them.
//! - [`own`]: proving your own keys, and your post-quantum key's lifecycle.
//! - [`dm`]: the DM format and downgrade rules.
//! - [`manager`]: the state machine ([`KeyManager`]): group-key epochs, held members, rotations and shares after a
//!   leave or kick, DM peers, calls.
//! - [`run`]: the request loops the app drives: a key job ([`run::JobRun`]) and ready() ([`run::ReadyRun`]).
//! - [`state`]: what is persisted between runs ([`Persisted`], schema [`SCHEMA_VERSION`]).
//!
//! No I/O, no clock (`now` is passed in, in ms), no async. All cryptography is cindrly-crypto's.

pub mod dm;
pub mod manager;
pub mod own;
pub mod pins;
pub mod records;
pub mod run;
pub mod state;

#[cfg(test)]
pub(crate) mod fixtures;

pub use manager::{Action, Directory, Dm, KeyManager, MapDirectory, NoLookups, Server, Step};
pub use state::{Persisted, SCHEMA_VERSION};

//! The content (word) filter, cindrly-filter (M4 spec §6.7): wordfilter.js in Rust. Owned by package TRUST.
//!
//! The lists are compiled once ([`WordFilter::new`]) and asked per message ([`WordFilter::check`]); the reader's
//! own list is sealed with the personal vault key (e2ee.js sealVault 'wordfilter', bound to the account), as
//! wordfilter-app.js keeps it.

use flutter_rust_bridge::frb;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FilterAction {
    None,
    Hide,
    Blur,
}

/// What the filter says about one message: the action and which list matched ("me" or a server id), and the entry
/// that matched (None for TOO_COSTLY: the text would take too long to check, so it counts as matching).
#[derive(Debug, Clone)]
pub struct FilterVerdict {
    pub action: FilterAction,
    pub by: Option<String>,
    pub entry: Option<String>,
}

impl FilterVerdict {
    fn none() -> FilterVerdict {
        FilterVerdict { action: FilterAction::None, by: None, entry: None }
    }
}

/// The reader's lists, compiled: `[{"by": "me" | <serverId>, "action": "hide" | "blur", "words": [...]}]`, the
/// reader's own first (wordfilter-app.js check: the own list first, then the server's; hiding wins).
#[frb(opaque)]
pub struct WordFilter {
    lists: Vec<(String, FilterAction, cindrly_filter::Matcher)>,
}

impl WordFilter {
    #[frb(sync)]
    pub fn new(lists_json: String) -> Result<WordFilter, String> {
        let v: serde_json::Value = serde_json::from_str(&lists_json).map_err(|e| e.to_string())?;
        let mut lists = vec![];
        for l in v.as_array().ok_or("expected a JSON array")? {
            let by = l["by"].as_str().unwrap_or("me").to_owned();
            let action = if l["action"].as_str() == Some("blur") { FilterAction::Blur } else { FilterAction::Hide };
            let words: Vec<String> = l["words"]
                .as_array()
                .map_or(vec![], |a| a.iter().filter_map(|w| w.as_str().map(str::to_owned)).collect());
            let m = cindrly_filter::Matcher::compile(&words);
            if m.size() > 0 {
                lists.push((by, action, m));
            }
        }
        Ok(WordFilter { lists })
    }

    /// wordfilter-app.js check(): the message's text (textOfMessage) as typed and as shown.
    #[frb(sync)]
    pub fn check(&self, text: String) -> FilterVerdict {
        let readings = cindrly_filter::readings(&text);
        let mut out = FilterVerdict::none();
        for (by, action, m) in &self.lists {
            if out.action == FilterAction::Hide {
                break;
            }
            if let Some(hit) = m.find(&readings) {
                if out.action == FilterAction::None || *action == FilterAction::Hide {
                    out = FilterVerdict {
                        action: *action,
                        by: Some(by.clone()),
                        entry: (hit != cindrly_filter::TOO_COSTLY).then_some(hit),
                    };
                }
            }
        }
        out
    }

    /// Whether any list has entries (nothing to check otherwise).
    #[frb(sync)]
    pub fn is_empty(&self) -> bool {
        self.lists.is_empty()
    }
}

/// wordfilter.js check over the reader's enabled lists, compiled for this one call ([`WordFilter`] keeps them).
#[frb(sync)]
pub fn filter_check(lists_json: String, text: String) -> Result<FilterVerdict, String> {
    Ok(WordFilter::new(lists_json)?.check(text))
}

/// wordfilter.js parseEntry: Err with the web's sentence when an entry can't be added.
#[frb(sync)]
pub fn filter_validate_entry(entry: String) -> Result<(), String> {
    cindrly_filter::validate_entry(&entry)
}

/// One entry the list editor refused, and why (wordfilter.js parseList).
#[derive(Debug, Clone)]
pub struct FilterEntryError {
    pub entry: String,
    pub error: String,
}

/// wordfilter.js parseList: the entries to keep and what was wrong with the others.
#[derive(Debug, Clone)]
pub struct ParsedFilterList {
    pub entries: Vec<String>,
    pub errors: Vec<FilterEntryError>,
}

/// wordfilter.js parseList over what was typed (one entry per line, or separated by commas).
#[frb(sync)]
pub fn filter_parse_list(input: String) -> ParsedFilterList {
    let p = cindrly_filter::parse_list_text(&input);
    ParsedFilterList {
        entries: p.entries,
        errors: p.errors.into_iter().map(|(entry, error)| FilterEntryError { entry, error }).collect(),
    }
}

/// The list as typed against one text (the editor's "Try it"): the entry that matched, "…" (TOO_COSTLY), or None.
#[frb(sync)]
pub fn filter_try(entries: Vec<String>, text: String) -> Option<String> {
    cindrly_filter::Matcher::compile(&entries).find(&cindrly_filter::readings(&text))
}

/// Seals the own list (`body_json`: `{v, n, words, action, off}`; padded here) with the personal vault key derived
/// from the identity key, bound to `my_id`, as wordfilter-app.js save().
#[frb(sync)]
pub fn filter_seal(identity_pkcs8: Vec<u8>, my_id: String, body_json: String) -> Result<String, String> {
    let secret = cindrly_crypto::identity::secret_from_pkcs8(&identity_pkcs8).map_err(|e| e.to_string())?;
    let mut body = match serde_json::from_str::<serde_json::Value>(&body_json).map_err(|e| e.to_string())? {
        serde_json::Value::Object(o) => o,
        _ => return Err("expected a JSON object".into()),
    };
    cindrly_crypto::blobs::pad_vault_body(&mut body, cindrly_filter::PAD);
    let key = cindrly_crypto::blobs::vault_key(&secret);
    Ok(cindrly_crypto::blobs::seal_vault(&key, "wordfilter", &my_id, &serde_json::Value::Object(body)))
}

/// Opens the own list sealed by [`filter_seal`] (or the web), cleaned as wordfilter-app.js clean() does:
/// `{n, words, action, off}`.
#[frb(sync)]
pub fn filter_unseal(identity_pkcs8: Vec<u8>, my_id: String, sealed: String) -> Result<String, String> {
    let secret = cindrly_crypto::identity::secret_from_pkcs8(&identity_pkcs8).map_err(|e| e.to_string())?;
    let key = cindrly_crypto::blobs::vault_key(&secret);
    let body = cindrly_crypto::blobs::open_vault(&key, "wordfilter", &my_id, &sealed).map_err(|e| e.to_string())?;
    Ok(cindrly_filter::clean_own_list(&body).to_string())
}

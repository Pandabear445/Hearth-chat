//! The server's REST API as public/js/api.js calls it: JSON bodies, `Authorization: Bearer <token>`, and errors as
//! `{ error, code }` with the HTTP status (plus Retry-After on 429 and codeUsed after a spent two-factor code).

use serde_json::Value;
use std::time::Duration;

/// A refused or failed request.
#[derive(Debug, Clone)]
pub struct ApiError {
    /// 0: no answer (network).
    pub status: u16,
    pub code: Option<String>,
    pub message: String,
    pub retry_after: Option<u64>,
    pub code_used: bool,
}

impl std::fmt::Display for ApiError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(
            f,
            "{} ({}{})",
            self.message,
            self.status,
            self.code.as_deref().map(|c| format!(", {c}")).unwrap_or_default()
        )
    }
}

pub struct Rest {
    pub base: String,
    pub token: Option<String>,
    /// Extra headers on every request (tests: X-Forwarded-For, so each test account counts as its own network).
    pub headers: Vec<(String, String)>,
    agent: ureq::Agent,
}

impl Rest {
    pub fn new(base: &str) -> Rest {
        let agent: ureq::Agent = ureq::Agent::config_builder()
            .http_status_as_error(false)
            .timeout_global(Some(Duration::from_secs(60)))
            .user_agent("cindrly-bot")
            .build()
            .into();
        Rest { base: base.trim_end_matches('/').to_string(), token: None, headers: Vec::new(), agent }
    }

    pub fn call(&self, method: &str, path: &str, body: Option<&Value>) -> Result<Value, ApiError> {
        let url = format!("{}/api{}", self.base, path);
        let net = |e: ureq::Error| ApiError {
            status: 0,
            code: None,
            message: e.to_string(),
            retry_after: None,
            code_used: false,
        };
        let mut resp = match (method, body) {
            ("GET", _) | ("DELETE", None) => {
                let mut r = if method == "GET" { self.agent.get(&url) } else { self.agent.delete(&url) };
                for (k, v) in self.auth_headers() {
                    r = r.header(k, v);
                }
                r.call().map_err(net)?
            }
            (m, b) => {
                let mut r = match m {
                    "POST" => self.agent.post(&url),
                    "PUT" => self.agent.put(&url),
                    "PATCH" => self.agent.patch(&url),
                    _ => self.agent.delete(&url).force_send_body(),
                };
                for (k, v) in self.auth_headers() {
                    r = r.header(k, v);
                }
                r.content_type("application/json").send(b.unwrap_or(&Value::Null).to_string()).map_err(net)?
            }
        };
        let status = resp.status().as_u16();
        let retry_after = resp.headers().get("retry-after").and_then(|v| v.to_str().ok()).and_then(|v| v.parse().ok());
        let text = resp.body_mut().read_to_string().unwrap_or_default();
        let data: Value = serde_json::from_str(&text).unwrap_or(Value::Null);
        if (200..300).contains(&status) {
            return Ok(data);
        }
        Err(ApiError {
            status,
            code: data["code"].as_str().map(str::to_string),
            message: data["error"].as_str().map(str::to_string).unwrap_or_else(|| format!("Request failed ({status})")),
            retry_after,
            code_used: data["codeUsed"] == Value::Bool(true),
        })
    }

    fn auth_headers(&self) -> Vec<(String, String)> {
        let mut h = self.headers.clone();
        if let Some(t) = &self.token {
            h.push(("Authorization".into(), format!("Bearer {t}")));
        }
        h
    }

    pub fn get(&self, path: &str) -> Result<Value, ApiError> {
        self.call("GET", path, None)
    }

    pub fn post(&self, path: &str, body: &Value) -> Result<Value, ApiError> {
        self.call("POST", path, Some(body))
    }
}

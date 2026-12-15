//! Differential replay (milestone M2): traces of the web client's REAL secure.js, made by apps/vectors/keys-diff.mjs,
//! replayed event by event on [`KeyManager`]. After every event the Rust manager must have made the same decisions:
//! the same epochs held and written with, the same requests (to whom each key copy went, in which format, with which
//! keys, whom it deferred), the same warnings, notices, timers, ready() answer, pins and stored records.
//!
//! - `out/keys-diff.json` (committed): the targeted sequences, one per POLICY.md rule group.
//! - `CINDRLY_KEYS_DIFF=<file>[:<file>...]`: more traces, e.g. 500 seeded random sequences made in CI with
//!   `node keys-diff.mjs --random 500 --out <file>`.
mod common;

use cindrly_keys::dm::{DmWrite, DmWriteRefused};
use cindrly_keys::manager::{DmOpened, GroupOpened};
use cindrly_keys::own::DeviceAccounts;
use cindrly_keys::own::PqNeed;
use cindrly_keys::pins::PqKeyRecord;
use cindrly_keys::pins::Trust;
use cindrly_keys::run::{JobRun, ReadyRun, ReadyStep, RotateAnswer};
use cindrly_keys::state::ServerKeyState;
use cindrly_keys::{Action, Dm, KeyManager, MapDirectory, Persisted, Server, Step};
use common::{manager_for, obj, person};
use serde_json::{json, Value};
use std::collections::{BTreeMap, VecDeque};

enum Timer {
    Backup(String),
    Maintain(String),
}

struct Replay {
    km: KeyManager,
    dir: MapDirectory,
    /// What this manager sent that the server hands back: "sid|epoch|bob" -> wrap, "sid|epoch" -> key check.
    mine: BTreeMap<String, String>,
    checks: BTreeMap<String, String>,
    timers: Vec<(f64, Timer)>,
    responses: BTreeMap<String, VecDeque<Value>>,
    now: f64,
    // This event's decisions.
    reqs: Vec<Value>,
    warnings: Vec<String>,
    keys_changed: Vec<Value>,
    need_password: Vec<Value>,
    // What the app knows and hands the manager again after a restart.
    servers: Vec<Server>,
    dms: Vec<Dm>,
    e2ee_since: f64,
}

fn fmt(w: &str) -> &str {
    match w.split(':').next() {
        Some(v @ ("w1" | "w2")) => v,
        _ => "?",
    }
}
fn fmts<K: ToString>(wraps: &BTreeMap<K, String>) -> Value {
    Value::Object(wraps.iter().map(|(k, w)| (k.to_string(), json!(fmt(w)))).collect())
}
fn need(n: Option<PqNeed>) -> Value {
    match n {
        None => Value::Null,
        Some(PqNeed::Seed) => json!("seed"),
        Some(PqNeed::Publish) => json!("publish"),
        Some(PqNeed::Upgrade) => json!("upgrade"),
    }
}
fn trust(t: Option<Trust>) -> Value {
    match t {
        None => Value::Null,
        Some(Trust::Now) => json!("now"),
        Some(Trust::New) => json!("new"),
        Some(Trust::Pinned) => json!("pinned"),
        Some(Trust::Listed) => json!("listed"),
    }
}
fn refused(e: &DmWriteRefused) -> &'static str {
    match e {
        DmWriteRefused::NeedPassword => "need_password",
        DmWriteRefused::Untrusted => "untrusted",
        DmWriteRefused::OwnKeyMismatch => "own_key_mismatch",
        _ => "error",
    }
}
fn text_of(p: &Value) -> Value {
    json!(match p.get("t") {
        Some(Value::String(t)) => t.clone(),
        None | Some(Value::Null) => String::new(),
        Some(x) => x.to_string(),
    })
}
fn sorted(mut v: Vec<Value>) -> Vec<Value> {
    v.sort_by_key(|x| x.to_string());
    v
}

impl Replay {
    fn answer(&mut self, key: &str) -> Value {
        self.responses
            .get_mut(key)
            .and_then(VecDeque::pop_front)
            .unwrap_or_else(|| panic!("the Rust manager sent {key}, which secure.js didn't (or more often)"))
    }

    /// A key state from the trace, with the wraps and checks this manager made in place of secure.js's.
    fn state(&self, v: &Value) -> ServerKeyState {
        let mut v = v.clone();
        if let Some(keys) = v.get_mut("keys").and_then(Value::as_array_mut) {
            for k in keys {
                if let Some(r) = k["wrapped"].get("$mine").and_then(Value::as_str) {
                    let w = self.mine.get(r).unwrap_or_else(|| {
                        panic!("the server holds a copy {r} secure.js made and the Rust manager didn't")
                    });
                    k["wrapped"] = json!(w);
                }
                if let Some(r) = k["check"].get("$check").and_then(Value::as_str) {
                    k["check"] = json!(self.checks.get(r).unwrap_or_else(|| panic!("no key check of ours for {r}")));
                }
            }
        }
        ServerKeyState::from_json(&v)
    }

    fn run(&mut self, actions: Vec<Action>) {
        for a in actions {
            match a {
                Action::KeyWarning { user_id } => self.warnings.push(user_id),
                Action::KeysChanged { server_id, added, held_changed } => {
                    self.keys_changed.push(json!([server_id, added, held_changed]))
                }
                Action::ReportBadKey { server_id, epoch } => {
                    self.reqs.push(json!({ "req": "bad", "sid": server_id, "epoch": epoch }));
                    self.answer(&format!("POST /servers/{server_id}/keys/bad"));
                }
                Action::KeepForMyself { server_id, wraps } => {
                    self.reqs.push(json!({ "req": "self", "sid": server_id, "epochs": fmts(&wraps) }));
                    for (e, w) in &wraps {
                        self.mine.insert(format!("{server_id}|{e}|{}", self.km.my_id()), w.clone());
                    }
                    self.answer(&format!("POST /servers/{server_id}/keys/self"));
                    let epochs: Vec<u64> = wraps.keys().copied().collect();
                    self.km.keep_done(&server_id, &epochs);
                }
                Action::Job { server_id, steps } => {
                    let mut job = JobRun::new(&server_id, steps);
                    while let Some(step) = job.next_step() {
                        let more = match step {
                            Step::Rotate(p) => {
                                let a = self.post_rotate(&server_id, &p);
                                job.rotated(&mut self.km, a, self.now, &mut self.dir)
                            }
                            Step::Share(p) => {
                                let stale = self.post_share(&server_id, &p);
                                job.shared(&mut self.km, Ok(stale))
                            }
                        };
                        self.run(more);
                    }
                    let more = job.finish(&mut self.km, self.now, &mut self.dir);
                    self.run(more);
                }
                Action::ScheduleBackup { server_id, delay_ms, .. } => {
                    self.timers.push((delay_ms, Timer::Backup(server_id)))
                }
                Action::ScheduleMaintain { server_id, delay_ms } => {
                    self.timers.push((delay_ms, Timer::Maintain(server_id)))
                }
                Action::RefreshUsers { ids } => {
                    for id in ids {
                        if let Some(x) = self.dir.users.get(&id).cloned() {
                            self.km.user_fetched(&id, &x);
                        }
                    }
                }
                Action::NeedPassword { why } => self.need_password.push(need(why)),
                Action::RefreshServer { server_id } => self.refresh(&server_id),
                Action::PqUpgraded | Action::DmKeysArrived | Action::CheckPqSoon { .. } => {}
            }
        }
    }

    /// POST keys/share: the members the server said were stale.
    fn post_share(&mut self, sid: &str, p: &cindrly_keys::manager::SharePlan) -> Vec<String> {
        self.reqs.push(
            json!({ "req": "share", "sid": sid, "epoch": p.epoch, "to": fmts(&p.wraps), "pubs": p.pubs, "pqs": p.pqs }),
        );
        let a = self.answer(&format!("POST /servers/{sid}/keys/share"));
        a["stale"].as_array().map_or(vec![], |x| x.iter().filter_map(|s| s.as_str().map(str::to_owned)).collect())
    }

    /// POST keys/rotate: the server's answer.
    fn post_rotate(&mut self, sid: &str, p: &cindrly_keys::manager::RotatePlan) -> RotateAnswer {
        let me = self.km.my_id().to_owned();
        let mut deferred = p.deferred.clone();
        deferred.sort();
        self.reqs.push(json!({ "req": "rotate", "sid": sid, "epoch": p.epoch, "to": fmts(&p.wraps), "pubs": p.pubs, "pqs": p.pqs, "deferred": deferred }));
        if let Some(w) = p.wraps.get(&me) {
            self.mine.insert(format!("{sid}|{}|{me}", p.epoch), w.clone());
        }
        self.checks.insert(format!("{sid}|{}", p.epoch), p.check.clone());
        let a = self.answer(&format!("POST /servers/{sid}/keys/rotate"));
        if let Some(code) = a.get("error").and_then(Value::as_str) {
            return Err(Some(code.to_owned()));
        }
        Ok(Some(self.state(&a["state"])))
    }

    /// GET /servers/:id/keys, applied (secure.js refresh).
    fn refresh(&mut self, sid: &str) {
        self.reqs.push(json!({ "req": "state", "sid": sid }));
        let a = self.answer(&format!("GET /servers/{sid}/keys"));
        let st = self.state(&a);
        let more = self.km.apply_state(st, self.now, &mut self.dir);
        self.run(more);
    }

    /// secure.js ready(): the crate's ReadyRun, driven as the app drives it (J-1..J-4).
    fn ready(&mut self, sid: &str) -> Value {
        let mut run = ReadyRun::new(sid);
        loop {
            let (acts, step) = run.next(&mut self.km, self.now, &mut self.dir);
            self.run(acts);
            match step {
                ReadyStep::Done { epoch } => return json!({ "epoch": epoch }),
                ReadyStep::Failed { code } => return json!({ "error": code }),
                ReadyStep::Continue => {}
                ReadyStep::Rotate(p) => {
                    let a = self.post_rotate(sid, &p);
                    let more = run.rotated(&mut self.km, a, self.now, &mut self.dir);
                    self.run(more);
                }
                // (secure.js's 1.5 s wait fires at once in the trace: no state arrives meanwhile.)
                ReadyStep::Refresh => self.refresh(sid),
            }
        }
    }
}

fn pq_record(v: &Value) -> Option<PqKeyRecord> {
    if v.is_null() {
        return None;
    }
    let s = |k: &str| v.get(k).and_then(Value::as_str).map(str::to_owned);
    Some(PqKeyRecord { public_key: s("publicKey"), pq_public_key: s("pqPublicKey"), pq_sig: s("pqSig") })
}

fn deferred_js(km: &KeyManager) -> Value {
    Value::Object(km.state.deferred.iter().map(|(k, ids)| (k.clone(), json!(ids))).collect())
}

/// Replays one sequence; Err(where it first differs).
fn replay(seq: &Value, bob: &common::Person) -> Result<usize, String> {
    let me = obj(&seq["me"]);
    let mode = seq["meMode"].as_str().unwrap();
    let km = manager_for(bob, &me, mode == "seed" || mode == "stale");
    let mut r = Replay {
        km,
        // (The fake server answers secure.js's batch requests: someone it leaves out has no key listed.)
        dir: MapDirectory { batch_answered: true, ..Default::default() },
        mine: BTreeMap::new(),
        checks: BTreeMap::new(),
        timers: vec![],
        responses: BTreeMap::new(),
        now: 0.0,
        reqs: vec![],
        warnings: vec![],
        keys_changed: vec![],
        need_password: vec![],
        servers: vec![],
        dms: vec![],
        e2ee_since: 0.0,
    };
    let events = seq["events"].as_array().unwrap();
    for (i, ev) in events.iter().enumerate() {
        r.now = ev["now"].as_f64().unwrap();
        r.reqs.clear();
        r.warnings.clear();
        r.keys_changed.clear();
        r.need_password.clear();
        r.responses = ev["responses"]
            .as_object()
            .unwrap()
            .iter()
            .map(|(k, v)| (k.clone(), v.as_array().unwrap().iter().cloned().collect()))
            .collect();
        if let Some(d) = ev.get("dir").and_then(Value::as_object) {
            r.dir.users = d.iter().map(|(k, v)| (k.clone(), obj(v))).collect();
            r.dir.pq_keys = ev["pqDir"]
                .as_object()
                .unwrap()
                .iter()
                .filter_map(|(k, v)| pq_record(v).map(|p| (k.clone(), p)))
                .collect();
        }
        let mut out = Value::Null;
        match ev["ev"].as_str().unwrap() {
            "start" | "directory" => {}
            "servers" => {
                let servers: Vec<Server> = ev["servers"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .map(|s| Server {
                        id: s["id"].as_str().unwrap().into(),
                        member_ids: s["memberIds"]
                            .as_array()
                            .unwrap()
                            .iter()
                            .map(|x| x.as_str().unwrap().into())
                            .collect(),
                        channels: s["channels"]
                            .as_array()
                            .unwrap()
                            .iter()
                            .map(|c| (c["id"].as_str().unwrap().to_owned(), c["type"] == "voice"))
                            .collect(),
                    })
                    .collect();
                r.servers = servers.clone();
                r.km.set_servers(servers);
            }
            "user" => r.km.user_update(&obj(&ev["user"])),
            // app.js setUser for your own id.
            "self" => r.km.own_update(&obj(&ev["user"])),
            "e2ee" => {
                r.e2ee_since = ev["at"].as_f64().unwrap();
                r.km.set_e2ee_since(r.e2ee_since);
            }
            "restart" => {
                // What the app stored, and S.me as it is; nothing of the session (keys, users, timers).
                let me = r.km.me().clone();
                let stored = Persisted::from_json(&r.km.export_state(), &bob.id).expect("the stored state reads back");
                let mut km = KeyManager::new(&bob.id, bob.secret.clone(), Some(stored));
                km.adopt_new_signing_key(
                    &me,
                    &bob.sign_public_key,
                    bob.sign_key.clone(),
                    &mut DeviceAccounts::default(),
                )
                .expect("own keys prove");
                km.set_me(me);
                if let Some(seed) = r.km.pq_seed().copied() {
                    km.hold_pq_seed(Some(seed));
                }
                km.set_servers(r.servers.clone());
                km.set_dms(r.dms.clone());
                km.set_e2ee_since(r.e2ee_since);
                r.km = km;
                r.timers.clear();
            }
            "legacy" => {
                let ok = r.km.legacy_allowed(
                    ev["authorId"].as_str().unwrap(),
                    ev["bot"].as_bool().unwrap(),
                    ev["at"].as_f64().unwrap(),
                    &mut r.dir,
                );
                out = json!({ "shown": ok });
            }
            "accept" => out = json!(r.km.accept_keys(&obj(&ev["user"]), r.now)),
            "state" => {
                let st = r.state(&ev["state"]);
                let a = r.km.apply_state(st, r.now, &mut r.dir);
                r.run(a);
            }
            "tick" => {
                for (_, t) in std::mem::take(&mut r.timers) {
                    let a = match t {
                        Timer::Backup(sid) => r.km.backup_fired(&sid, r.now, &mut r.dir),
                        Timer::Maintain(sid) => r.km.maintain(&sid, false, r.now, &mut r.dir),
                    };
                    r.run(a);
                }
            }
            "ready" => out = r.ready(ev["sid"].as_str().unwrap()),
            "dms" => {
                let dms: Vec<Dm> = ev["dms"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .map(|d| Dm {
                        id: d["id"].as_str().unwrap().into(),
                        user_id: d["userId"].as_str().map(str::to_owned),
                    })
                    .collect();
                r.dms = dms.clone();
                r.km.set_dms(dms);
            }
            "dmWrite" => {
                let mut acts = vec![];
                let payload = ev["payload"].to_string();
                out = match r.km.encrypt_dm(ev["dmId"].as_str().unwrap(), &payload, r.now, &mut r.dir, &mut acts) {
                    Ok(sealed) => {
                        let prefix = sealed.text.split(':').next().unwrap_or_default().to_owned();
                        let want = match sealed.format {
                            DmWrite::D2 => "d2",
                            DmWrite::D3 => "d3",
                        };
                        assert_eq!(prefix, want, "the text is in the format decided");
                        json!({ "format": want })
                    }
                    Err(e) => json!({ "error": refused(&e) }),
                };
                r.run(acts);
            }
            "dmOpen" => {
                let mut acts = vec![];
                let o = r.km.open_dm(
                    ev["dmId"].as_str().unwrap(),
                    ev["authorId"].as_str().unwrap(),
                    ev["text"].as_str().unwrap(),
                    ev["at"].as_f64().unwrap(),
                    r.now,
                    &mut r.dir,
                    &mut acts,
                );
                out = match o {
                    DmOpened::PendingPq => json!({ "pending": true }),
                    DmOpened::Error => json!({ "error": true }),
                    DmOpened::Opened { payload, legacy, no_pq, key_note } => {
                        json!({ "t": text_of(&payload), "legacy": legacy, "noPq": no_pq, "keyNote": trust(key_note) })
                    }
                };
                r.run(acts);
            }
            "msg" => {
                let o = r.km.open_group(
                    ev["sid"].as_str().unwrap(),
                    ev["channelId"].as_str().unwrap(),
                    ev["authorId"].as_str().unwrap(),
                    ev["text"].as_str().unwrap(),
                    ev["at"].as_f64().unwrap(),
                    r.now,
                    &mut r.dir,
                );
                out = match o {
                    GroupOpened::Pending { pq, before } => json!({ "pending": true, "pq": pq, "before": before }),
                    GroupOpened::Error => json!({ "error": true }),
                    GroupOpened::Opened { payload, verified, key_note } => {
                        json!({ "t": text_of(&payload), "verified": verified, "keyNote": trust(key_note) })
                    }
                };
            }
            "sdp" => {
                let sig = ev["sig"].as_str().unwrap();
                out = match r.km.check_sdp(
                    ev["room"].as_str().unwrap(),
                    ev["from"].as_str().unwrap(),
                    ev["kind"].as_str().unwrap(),
                    ev["sdp"].as_str(),
                    sig,
                    r.now,
                    &mut r.dir,
                ) {
                    Ok(()) => json!({ "ok": true }),
                    Err(why) => json!({ "ok": false, "why": why.why() }),
                };
            }
            other => panic!("unknown event {other}"),
        }
        let o = &ev["obs"];
        let sids: Vec<String> = o["held"].as_object().unwrap().keys().cloned().collect();
        let mut warnings = r.warnings.clone();
        warnings.sort();
        let mut timers: Vec<f64> = r.timers.iter().map(|(d, _)| *d).collect();
        timers.sort_by(f64::total_cmp);
        let got = json!({
            "held": sids.iter().map(|s| (s.clone(), json!(r.km.held_epochs(s)))).collect::<serde_json::Map<_, _>>(),
            "cur": sids.iter().map(|s| (s.clone(), json!(r.km.current_key(s).map(|(e, _)| e)))).collect::<serde_json::Map<_, _>>(),
            "waitingPq": sids.iter().filter(|s| r.km.waiting_for_pq(s)).collect::<Vec<_>>(),
            "reqs": sorted(r.reqs.clone()),
            "warnings": warnings,
            "keysChanged": sorted(r.keys_changed.clone()),
            "timers": timers,
            "needPassword": r.need_password,
            "pins": r.km.state.pins.to_js()["pins"],
            "seen": r.km.state.pins.to_js()["seen"],
            "deferred": deferred_js(&r.km),
            "pqSelf": r.km.state.own_pq_pin,
            "dmPq": r.km.state.dm_pq.iter().map(|(k, d)| {
                let mut o = json!({});
                if d.pq {
                    o["pq"] = json!(1);
                }
                if d.first > 0 {
                    o["first"] = json!(d.first);
                }
                (k.clone(), o)
            }).collect::<serde_json::Map<_, _>>(),
            "dmPeers": r.km.state.dm_peers,
            "out": out,
        });
        let want = {
            let mut w = o.clone();
            // (JSON numbers: compare as numbers.)
            w["timers"] =
                json!(o["timers"].as_array().unwrap().iter().map(|x| x.as_f64().unwrap()).collect::<Vec<_>>());
            w
        };
        for k in want.as_object().unwrap().keys() {
            if got[k] != want[k] {
                return Err(format!(
                    "event {i} ({}{}): {k} differs\n  secure.js: {}\n  Rust:      {}\n  (answers: secure.js {}, Rust {})",
                    ev["ev"].as_str().unwrap(),
                    ev.get("sid").and_then(Value::as_str).map(|s| format!(" {s}")).unwrap_or_default(),
                    want[k],
                    got[k],
                    want["out"],
                    got["out"]
                ));
            }
        }
        let left: Vec<&String> = r.responses.iter().filter(|(_, q)| !q.is_empty()).map(|(k, _)| k).collect();
        if !left.is_empty() {
            return Err(format!("event {i}: secure.js sent {left:?}, which the Rust manager didn't"));
        }
    }
    Ok(events.len())
}

fn replay_file(v: &Value) -> (usize, usize, Vec<String>) {
    let bob = person(&v["people"]["bob"]);
    let mut events = 0;
    let mut fails = vec![];
    let seqs = v["sequences"].as_array().unwrap();
    for seq in seqs {
        match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| replay(seq, &bob))) {
            Ok(Ok(n)) => events += n,
            Ok(Err(e)) => fails.push(format!("{}: {e}", seq["name"].as_str().unwrap())),
            Err(p) => fails.push(format!(
                "{}: panicked: {}",
                seq["name"].as_str().unwrap(),
                p.downcast_ref::<String>()
                    .cloned()
                    .or_else(|| p.downcast_ref::<&str>().map(|s| s.to_string()))
                    .unwrap_or_default()
            )),
        }
    }
    (seqs.len(), events, fails)
}

fn report(what: &str, (n, events, fails): (usize, usize, Vec<String>)) {
    eprintln!("{what}: {} of {n} sequences ({events} events) decide as secure.js", n - fails.len());
    if !fails.is_empty() {
        panic!("{} sequences differ:\n{}", fails.len(), fails.join("\n\n"));
    }
}

#[test]
fn targeted_sequences_decide_as_secure_js() {
    let v = common::vectors("keys-diff.json");
    report("targeted", replay_file(&v));
}

#[test]
fn more_traces_from_the_environment() {
    let Ok(paths) = std::env::var("CINDRLY_KEYS_DIFF") else { return };
    for p in paths.split(':').filter(|p| !p.is_empty()) {
        let text = std::fs::read_to_string(p).unwrap_or_else(|e| panic!("{p}: {e}"));
        let v: Value = serde_json::from_str(&text).unwrap();
        report(p, replay_file(&v));
    }
}

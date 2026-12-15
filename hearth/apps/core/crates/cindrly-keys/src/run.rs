//! The two request loops of secure.js the app runs for the manager, as state machines it drives: a key job (H-1,
//! maintain's rotate / share / owed shares, stopping at the first request that fails) and ready() (J-1..J-4: up to
//! four tries, rotating itself when the key needs refreshing, refreshing the state between tries). The app does the
//! I/O and runs every list of actions returned, in order, before it calls the next method: some decisions depend on
//! what those actions did (users refreshed, a state applied).
//!
//! The differential test (tests/diff.rs) drives secure.js's traces through exactly these, so the loops the app runs
//! are the ones checked against secure.js.

use crate::manager::{RotatePlan, LIMITED};
use crate::state::ServerKeyState;
use crate::{Action, Directory, KeyManager, Step};
use serde::Serialize;
use std::collections::VecDeque;

/// What the server answered to a posted rotation: Ok(the key state it answered with, if any), or Err(its error code,
/// None when it gave none: a network failure, a plain error).
pub type RotateAnswer = Result<Option<ServerKeyState>, Option<String>>;

/// H-1: one key job ([`Action::Job`]): its requests in order, stopping at the first that fails.
#[derive(Debug)]
pub struct JobRun {
    server_id: String,
    steps: VecDeque<Step>,
    stopped: bool,
}

impl JobRun {
    pub fn new(server_id: &str, steps: Vec<Step>) -> JobRun {
        JobRun { server_id: server_id.to_owned(), steps: steps.into(), stopped: false }
    }
    pub fn server_id(&self) -> &str {
        &self.server_id
    }
    /// The next request to post; None once the job is over (all posted, or one failed): then call [`Self::finish`].
    pub fn next_step(&mut self) -> Option<Step> {
        if self.stopped {
            return None;
        }
        self.steps.pop_front()
    }
    /// The answer to a [`Step::Rotate`]. A refusal stops the job.
    pub fn rotated(
        &mut self,
        km: &mut KeyManager,
        answer: RotateAnswer,
        now: f64,
        dir: &mut dyn Directory,
    ) -> Vec<Action> {
        match answer {
            Ok(st) => km.rotate_done(&self.server_id, st, now, dir),
            Err(code) => {
                self.stopped = true;
                km.rotate_failed(&self.server_id, code.as_deref(), now)
            }
        }
    }
    /// The answer to a [`Step::Share`]: Ok(the members the server said were stale), or Err (it failed: the job stops).
    pub fn shared(&mut self, km: &mut KeyManager, answer: Result<Vec<String>, ()>) -> Vec<Action> {
        match answer {
            Ok(stale) => km.share_done(&self.server_id, &stale),
            Err(()) => {
                self.stopped = true;
                vec![]
            }
        }
    }
    /// The job is over ([`KeyManager::job_done`]).
    pub fn finish(self, km: &mut KeyManager, now: f64, dir: &mut dyn Directory) -> Vec<Action> {
        km.job_done(&self.server_id, now, dir)
    }
}

/// What ready() asks the app to do next. As JSON: `{"kind": "done", "epoch": …}`, `{"kind": "failed", "code": …}`,
/// `{"kind": "rotate", …the plan's fields}`, `{"kind": "refresh"}`, `{"kind": "continue"}`.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(tag = "kind", rename_all = "lowercase")]
pub enum ReadyStep {
    /// Write with this epoch's key ([`KeyManager::current_key`]).
    Done { epoch: u64 },
    /// ready() throws with this code (`unverified`, `need_password`, `rollback`, `no-key`, `untrusted`,
    /// `own_key_mismatch`, or the server's code for a refused rotation; `error` for a plain Error).
    Failed { code: String },
    /// Post this rotation, then call [`ReadyRun::rotated`] with the answer.
    Rotate(RotatePlan),
    /// GET /servers/:id/keys and apply it ([`KeyManager::apply_state`]; a failure is ignored). Then, when
    /// [`ReadyRun::wait_for_state`] says so, wait up to [`READY_WAIT_MS`] for a keys:state of this server. Then
    /// call [`ReadyRun::next`].
    Refresh,
    /// Run the actions returned with this step, then call [`ReadyRun::next`].
    Continue,
}

/// secure.js waitForState(serverId, 1500).
pub const READY_WAIT_MS: f64 = 1500.0;

/// The rotation errors ready() treats as "another member's app makes the key": wait for it like for a share.
const WAIT_ON: [&str; 2] = ["epoch", "members"];

#[derive(Debug, Clone, PartialEq)]
enum Phase {
    Start,
    Try,
    /// A rotation is posted: waiting for [`ReadyRun::rotated`].
    Rotating,
    /// The rotation is over (or none was made): job_done next. Some(code): it failed in a way ready() throws.
    EndRotation(Option<String>),
    /// job_done's actions ran: the outcome of this try.
    AfterRotation(Option<String>),
    /// A refresh is out: the next call is the next try.
    Refreshing,
    Over,
}

/// J-1..J-4, secure.js ready(serverId): drive with [`Self::next`] until it gives `Done` or `Failed`.
#[derive(Debug)]
pub struct ReadyRun {
    server_id: String,
    tries: u32,
    phase: Phase,
}

impl ReadyRun {
    pub fn new(server_id: &str) -> ReadyRun {
        ReadyRun { server_id: server_id.to_owned(), tries: 0, phase: Phase::Start }
    }
    pub fn server_id(&self) -> &str {
        &self.server_id
    }

    /// The next thing to do, with the actions to run first.
    pub fn next(&mut self, km: &mut KeyManager, now: f64, dir: &mut dyn Directory) -> (Vec<Action>, ReadyStep) {
        let sid = self.server_id.clone();
        match std::mem::replace(&mut self.phase, Phase::Try) {
            Phase::Start => {
                // J-1: held back here with others in the server: nothing to wait for.
                if let Some(e) = km.ready_blocked(&sid) {
                    return self.fail(e.code());
                }
            }
            Phase::Try => {}
            Phase::Refreshing => self.tries += 1,
            Phase::Rotating => {
                self.phase = Phase::Rotating;
                return (vec![], ReadyStep::Failed { code: "error".into() });
            }
            Phase::EndRotation(fail) => {
                self.phase = Phase::AfterRotation(fail);
                return (km.job_done(&sid, now, dir), ReadyStep::Continue);
            }
            Phase::AfterRotation(fail) => {
                if let Some(code) = fail {
                    return self.fail(&code);
                }
                if let Some((epoch, _)) = km.current_key(&sid) {
                    return self.done(epoch);
                }
                self.phase = Phase::Refreshing;
                return (vec![], ReadyStep::Refresh);
            }
            Phase::Over => {
                self.phase = Phase::Over;
                return (vec![], ReadyStep::Failed { code: "error".into() });
            }
        }
        // J-2: one try.
        if self.tries < 4 && !(self.tries > 0 && km.rolled_back(&sid)) {
            if let Some((epoch, _)) = km.current_key(&sid) {
                return self.done(epoch);
            }
            if km.ready_rotate_due(&sid, now) {
                let mut out = vec![];
                match km.begin_rotate(&sid, now, dir, &mut out) {
                    Ok(Some(plan)) => {
                        self.phase = Phase::Rotating;
                        return (out, ReadyStep::Rotate(plan));
                    }
                    Ok(None) => self.phase = Phase::EndRotation(None),
                    Err(w) => self.phase = Phase::EndRotation(Some(w.code().unwrap_or("error").to_owned())),
                }
                return (out, ReadyStep::Continue);
            }
            self.phase = Phase::Refreshing;
            return (vec![], ReadyStep::Refresh);
        }
        // J-3: why it gave up.
        let e = km.ready_error(&sid);
        self.fail(e.code())
    }

    /// The answer to the posted [`ReadyStep::Rotate`]. Run the actions, then call [`Self::next`].
    pub fn rotated(
        &mut self,
        km: &mut KeyManager,
        answer: RotateAnswer,
        now: f64,
        dir: &mut dyn Directory,
    ) -> Vec<Action> {
        let sid = self.server_id.clone();
        let (out, fail) = match answer {
            Ok(st) => (km.rotate_done(&sid, st, now, dir), None),
            Err(code) => {
                let out = km.rotate_failed(&sid, code.as_deref(), now);
                let code = code.unwrap_or_else(|| "error".into());
                let wait = WAIT_ON.contains(&code.as_str()) || LIMITED.contains(&code.as_str());
                (out, (!wait).then_some(code))
            }
        };
        self.phase = Phase::EndRotation(fail);
        out
    }

    /// After a [`ReadyStep::Refresh`] was applied: whether to wait for a keys:state before the next try (secure.js:
    /// no key yet and not rolled back).
    pub fn wait_for_state(&self, km: &KeyManager) -> bool {
        km.current_key(&self.server_id).is_none() && !km.rolled_back(&self.server_id)
    }

    fn done(&mut self, epoch: u64) -> (Vec<Action>, ReadyStep) {
        self.phase = Phase::Over;
        (vec![], ReadyStep::Done { epoch })
    }
    fn fail(&mut self, code: &str) -> (Vec<Action>, ReadyStep) {
        self.phase = Phase::Over;
        (vec![], ReadyStep::Failed { code: code.to_owned() })
    }
}

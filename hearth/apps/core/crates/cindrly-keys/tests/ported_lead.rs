//! Ported from hearth/test/keys-lead.test.js: its "static" test of secure.js maintain/backUp (which reads the source)
//! as behaviour. Who the server names as the lead is the server's, and stays with the JS suite (as do mapLimit and
//! pqModulusOk, which cindrly-crypto's own tests cover).

mod common;

use cindrly_keys::manager::{LEAD_WAIT_MS, SHARE_WAIT_MS};
use cindrly_keys::{Action, Step};
use common::world::*;
use serde_json::json;

const SID: &str = "s1";

fn jobs(out: &[Action]) -> Vec<&'static str> {
    out.iter()
        .filter_map(|a| if let Action::Job { steps, .. } = a { Some(steps) } else { None })
        .flatten()
        .map(|s| match s {
            Step::Rotate(_) => "rotate",
            Step::Share(_) => "share",
        })
        .collect()
}

fn backups(out: &[Action]) -> Vec<(f64, f64)> {
    out.iter()
        .filter_map(|a| {
            if let Action::ScheduleBackup { delay_ms, jitter_ms, .. } = a {
                Some((*delay_ms, *jitter_ms))
            } else {
                None
            }
        })
        .collect()
}

fn three() -> (P, P, P, Device) {
    let (a, b, c) = (P::new("ua"), P::new("ub"), P::new("uc"));
    let mut d = Device::new(&a);
    d.serve(&[&a, &b, &c]);
    d.servers(&[(SID, &[&a, &b, &c])]);
    (a, b, c, d)
}

#[test]
fn static_maintain_waits_for_the_lead_and_those_waiting_step_in_one_after_the_other() {
    // A rotation due, someone else the lead, this device the first named backup: it waits LEAD_WAIT, then steps in.
    let (_, _, _, mut d) = three();
    let out = d.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [], "needsRotation": true, "keyLead": "ub", "keyBackups": ["ua", "uc"] }));
    assert!(jobs(&out).is_empty(), "waits for the lead");
    assert_eq!(backups(&out), vec![(LEAD_WAIT_MS, 0.0)]);
    let out = d.km.backup_fired(SID, d.now, &mut d.dir);
    assert_eq!(jobs(&out), vec!["rotate"], "steps in when the lead didn't");
    // The second named backup waits twice as long; anyone not named waits after all of them, with some jitter.
    let (_, _, _, mut d) = three();
    let out = d.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [], "needsRotation": true, "keyLead": "ub", "keyBackups": ["uc", "ua"] }));
    assert_eq!(backups(&out), vec![(2.0 * LEAD_WAIT_MS, 0.0)]);
    let (_, _, _, mut d) = three();
    let out = d.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [], "needsRotation": true, "keyLead": "ub", "keyBackups": ["uc"] }));
    assert_eq!(backups(&out), vec![(2.0 * LEAD_WAIT_MS, 2000.0)]);
    // Handing the current key out waits SHARE_WAIT instead.
    let (a, _, _, mut d) = three();
    let raw1 = raw();
    let out = d.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [a.key(&raw1, SID, 1, &a, NOW)], "missing": ["uc"], "keyLead": "ub", "keyBackups": ["ua"] }));
    assert!(jobs(&out).is_empty());
    assert_eq!(backups(&out), vec![(SHARE_WAIT_MS, 0.0)]);
    // The lead itself goes at once.
    let (_, _, _, mut d) = three();
    let out = d.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [], "needsRotation": true, "keyLead": "ua" }));
    assert_eq!(jobs(&out), vec!["rotate"]);
}

#[test]
fn static_maintain_looks_again_after_a_state_it_was_busy_for() {
    let (a, _, _, mut d) = three();
    let raw1 = raw();
    let out = d.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [], "needsRotation": true, "keyLead": "ua" }));
    assert_eq!(jobs(&out), vec!["rotate"]);
    // While that job runs, a state comes in with someone missing the current key: nothing at once…
    let out = d.apply(json!({ "serverId": SID, "keyEpoch": 1, "keys": [a.key(&raw1, SID, 1, &a, NOW)], "missing": ["uc"], "keyLead": "ua" }));
    assert!(jobs(&out).is_empty(), "busy");
    // …and it's looked at again once the job is done.
    let out = d.km.rotate_failed(SID, Some("rotate_too_soon"), d.now);
    d.take(out);
    let out = d.km.job_done(SID, d.now, &mut d.dir);
    assert_eq!(jobs(&out), vec!["share"]);
}

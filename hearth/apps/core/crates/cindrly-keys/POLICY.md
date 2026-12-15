# cindrly-keys: the secure.js trust policy, rule by rule

This is the coverage checklist for milestone M2 (docs/NATIVE-APPS-PLAN.md §6). Every decision branch in
`hearth/public/js/secure.js` (sha256 `95047f07…c416c`) is listed with its line numbers, plus the pin-store functions
of `hearth/public/js/e2ee.js` (sha256 `37b6824a…72807`) that secure.js decides with. Each rule names where it lives
in Rust and how it is tested:

- **diff**: checked against the real secure.js running in Node, over seeded random event sequences and targeted
  sequences (`apps/vectors/keys-diff.mjs`, replayed by `tests/diff.rs`).
- **trust.json**: the recorded e2ee.js/secure.js story (`apps/vectors/gen-trust.mjs`, replayed in `pins.rs`).
- **unit**: a Rust test written from the secure.js lines cited (named in the row).
- **port**: a port of a test in `hearth/test/*.test.js` (`tests/ported.rs`; the test names are in that file).
- **out**: not a key-trust decision, or not run in the native core; the reason is given.

Rule ids (P-xx) are used in the Rust doc comments and test names.

## A. Records the server sends

| Id | secure.js | Rule | Rust | Tested |
|---|---|---|---|---|
| A-1 | 51-56 `cleanKeys` | A publicKey/signPublicKey not spelled canonically (e2ee.js canonicalKey) counts as null. | `records::UserRecord::clean_keys` | trust.json, diff |
| A-2 | 63-66 `mergeUser` | A record whose `id` differs from the one stored is ignored (the stored one is kept). | `records::merge_user` | unit `a2_record_for_another_id_is_ignored`, diff |
| A-3 | 67-68 `mergeUser`, 59 | A whole record (has a `publicKey` field) that leaves out `keysReset`, `deleted` or `bot` clears that mark; a partial record keeps what was there. | `records::merge_user` | unit `a3_marks_only_while_set`, port, diff |
| A-4 | 137, 590 `wrongAccount`/`sameAccount` | A fetched record for another id is never used (error `untrusted`). | `records::merge_user` + `KeyManager::users` refusing mismatched ids | unit, diff |

## B. People and trust

| Id | secure.js | Rule | Rust | Tested |
|---|---|---|---|---|
| B-1 | 135 `userWithKeys` | Your own record is the server's record overlaid with `S.me` and the **proven** keys, never the server's keys for you. | `KeyManager::user_with_keys` | unit, diff (own copies) |
| B-2 | 138-141 | Someone with a publicKey or `deleted` is taken from the cache; anyone else is fetched (`GET /users/:id`). | `KeyManager::user_with_keys` → `Need::users` | diff (the harness answers `Need`) |
| B-3 | 145 `awaitingVerify` | Held account-wide while `keysReset` is set. | `held::awaiting_verify` | port, diff |
| B-4 | 150-154 `isHeld` | Held in a server: the state's `held` list when it has one, else the account-wide mark (yours from `S.me`). | `KeyManager::is_held` | port, diff |
| B-5 | 155 `heldBack` | Never yourself; else `isHeld`. | `KeyManager::held_back` | port, diff |
| B-6 | 156-162 `trust` | You are always trusted. Others: checkPin; a change warns once per person until accepted (`onKeyWarning`); when ok, a listed PQ fingerprint is noted (notePqListed). | `KeyManager::trust` → `Action::KeyWarning` | trust.json, diff |
| B-7 | 163 `keyChanged` | Never for yourself; checkPin's `changed`. | `pins::PinStore::key_changed` | trust.json, diff |
| B-8 | 165 `keysChanged` | checkPins over a member list (pins first sight, notes listed PQ keys). | `KeyManager::keys_changed` | trust.json, diff |
| B-9 | 167 `acceptKeys` | acceptPin; false and nothing changes for a record with no identity key; on success the warning may come again and every PQ check is forgotten. | `KeyManager::accept_keys` | trust.json, diff |
| B-10 | 177-203 `keysOf` | Keys that may have made something written at `at`, best first, with trust `now`/`new`/`pinned`/`listed` (every branch: self → proven only; listed key `now` only beside the pinned identity key; pinned → `now` or, when changed, `pinned` until pinnedUntil; changed → listed key `new` unless already retired here; old pins; server-listed past keys `listed`). | `pins::PinStore::keys_of` | trust.json, diff |
| B-11 | 208-210 `signKeysFor` | `now`, plus `pinned` for the past. | `pins::PinStore::sign_keys_for` | trust.json |

## C. Your own keys

| Id | secure.js | Rule | Rust | Tested |
|---|---|---|---|---|
| C-1 | 224-227 `signsFor` | A signing key is yours if it signs a fresh `hearth-own-key|<id>|<16 random bytes>` that the listed public key verifies. | `own::signs_for` (cindrly_crypto::sign::signs_for) | unit |
| C-2 | 228-241 `ownKeysOk` | Your listed keys are used only once proven: identity key owned by your private key (ECDH round trip) and signing key signs for the listed signing public key. Re-proved whenever the listed keys or the signing key change; a success updates `proven`. | `KeyManager::own_keys_ok` | unit, port, diff |
| C-3 | 244 `ownKeys` | Only proven keys are ever reported as yours. | `KeyManager::own_keys` | unit |
| C-4 | 266-280 `provenAccounts`/`rememberAccount` | Identity key → account id this device proved, the 50 most recent, kept across sign-outs. | `own::DeviceAccounts` | unit `c4_fifty_most_recent` |
| C-5 | 289 `proveOwnKeys` | A start-up record with no id, or one for another account than the tab started as: `own_key_mismatch` (otherAccount). | `own::prove_own_keys` | unit, port |
| C-6 | 292 | An identity key that isn't canonical or isn't yours: `own_key_mismatch`. | `own::prove_own_keys` | unit, port |
| C-7 | 293-294 | An identity key this device proved for another id: refused (otherAccount). | `own::prove_own_keys` | unit, port |
| C-8 | 297-301 | With a signing key and its locked copy: the signing key must be canonical; the copy is unlocked with your identity key. | `own::prove_own_keys` | unit |
| C-9 | 302-317 | Without one: a new signing key is made and uploaded with proof; 409 → "changed on another device". | `own::ProveOutcome::NeedsSigningKey` + `own::adopt_new_signing_key` | unit (the upload itself is app I/O) |
| C-10 | 318-323 | The signing key must sign for its public key; then `proven` is set and the account remembered. | `own::prove_own_keys` | unit |

## D. Your post-quantum key

| Id | secure.js | Rule | Rust | Tested |
|---|---|---|---|---|
| D-1 | 337-344 `listedPqIsMine` | The PQ key listed for you counts only if your proven signing key signed it for your id and proven identity key. | `own::listed_pq_is_mine` | unit |
| D-2 | 349-353 `accountHasPq` | Evidence the account has a PQ key: noted evidence, a seed here, your own PQ pin, a listed key, a fingerprint in your user record, or any DM gone post-quantum. | `KeyManager::account_has_pq` | unit, diff |
| D-3 | 350 `notePqEvidence` | Evidence noted while the reason is `upgrade` switches it to `seed`. | `KeyManager::note_pq_evidence` | unit |
| D-4 | 364-379 `myPqForWriting` | Own keys unproven → `own_key_mismatch`. Listed-and-mine and the seed here matches → write with it (and pin your own PQ). Listed but no seed here → a stored seed that matches is adopted. No PQ evidence → `None` (P-256). Else `need_password`. | `KeyManager::my_pq_for_writing` | unit, diff |
| D-5 | 386-390 `needPassword` | Reported once per reason change. | `KeyManager::need_password` → `Action::NeedPassword` | unit |
| D-6 | 392-407 `adoptPq` | Adopting a seed stores it, pins your PQ fingerprint, clears the password need and error; `fresh` reports the upgrade; a changed seed looks again at every server waiting for it and at DMs. | `KeyManager::adopt_pq` | unit |
| D-7 | 430-492 `ensurePqKey` | The whole decision tree (password given: adopt envelope seed / put device seed back / publish envelope-or-device seed / one-time upgrade; no password: adopt / pin + stored seed / drop seed + `seed` / `publish` / `seed` / `upgrade`). | `own::ensure_pq_plan` | unit (one per branch) |
| D-8 | 493-513 | `pq_exists` → take the listed key if you signed it, then its seed from the envelope if the password is here, else `seed`. Other failures with a password keep the bar (`seed`/`publish`/`upgrade`). | `own::ensure_pq_plan_failed` | unit |
| D-9 | 519-527 `ownPqChanged` | A PQ key published by another device is taken only if your proven signing key signed it; otherwise none is listed. | `own::listed_pq_is_mine` | unit |

## E. Other people's post-quantum keys

| Id | secure.js | Rule | Rust | Tested |
|---|---|---|---|---|
| E-1 | 557 `pqKeyOf` | Yourself → myPqForWriting. | `KeyManager::pq_key_of` | diff |
| E-2 | 558-562 | No fingerprint listed: refused (`untrusted`, missing) if this device pinned a PQ key for them, else P-256 (`None`). | `pins::recipient_pq` | trust.json, diff |
| E-3 | 568-581 | Listed: the record must be for their current identity key, a signing key trusted *now* must exist and have signed it, and its fingerprint must be the listed one; else refused (cache dropped). Success pins the fingerprint. | `pins::check_pq_key` | trust.json, diff |
| E-4 | 535, 167 | Checks are cached per (id, fp, identity key) and forgotten when keys are accepted. | `Session::pq_checked` | unit |

## F. Group keys arriving (applyState)

| Id | secure.js | Rule | Rust | Tested |
|---|---|---|---|---|
| F-1 | 599-603 `rolledBack` | The server's current epoch is lower than one held: rolled back. | `pins::rolled_back` | unit, port, diff |
| F-2 | 604-609 `currentKey` | Write only with the current epoch, when no rotation is due, not rolled back, held, and not read-only (only a listed past key vouched for it). | `pins::current_epoch` | unit, port, diff |
| F-3 | 614-616 | `held` list changes are reported (member list shields). | `Action::KeysChanged{held_changed}` | diff |
| F-4 | 633 | A held epoch is skipped unless it is the current one and only read-only so far. | `KeyManager::apply_state` | diff |
| F-5 | 637 | An epoch above the current one: refused (untrusted sharer). | `pins::accept_group_key` | unit, port, diff |
| F-6 | 640-641 | The current key (no rotation due, server known) must come from a member or yourself. | `pins::accept_group_key` | unit, port, diff |
| F-7 | 643 | Your own copy only while your listed keys are proven. | `pins::accept_group_key` | unit, port, diff |
| F-8 | 644-645 | The wrapper's record (fetched if needed); trust() warns on a change. | `KeyManager::apply_state` | diff |
| F-9 | 650-654 | Signing keys that may vouch: `now`, and for older keys `pinned`; for older keys only, `listed` as a fallback. None → untrusted sharer. | `pins::accept_group_key` | unit, diff |
| F-10 | 659-670 | Unwrap with trusted keys; a bad signature falls back to listed keys (read-only); with none, a changed wrapper → untrusted sharer, else the error. | `pins::accept_group_key` | unit, diff |
| F-11 | 671 | The key check must match (`key check mismatch`). | `pins::accept_group_key` | unit, port, diff |
| F-12 | 672-675 | Stored; read-only marked or cleared; the generation bumps. | `KeyManager::apply_state` | diff |
| F-13 | 676-677 | Any copy that isn't w1 is PQ evidence. | `KeyManager::apply_state` | diff |
| F-14 | 678-681 | Re-kept for yourself: someone else's copy that isn't read-only, on a device that can write for you, unless the recovery key is stale and it is a w1 while you have a PQ key; your own w1 copy when you have a PQ key and the recovery key isn't stale. | `pins::keep_for_myself` | unit, port, diff |
| F-15 | 684 | `no_pq`: the server waits for the seed (looked at again when it arrives); PQ evidence. | `KeyManager::apply_state` | unit, diff |
| F-16 | 689 | A current key that fails (not untrusted sharer) is reported once per session (`POST keys/bad`). | `pins::KeyRefusal::report_bad` + `Session::reported` | unit, port, diff |
| F-17 | 692-696 | Then re-keeping, waiters, `onKeysChanged`, and maintain. | `KeyManager::apply_state` | diff |

## G. Keeping copies for yourself (keepForMyself)

| Id | secure.js | Rule | Rust | Tested |
|---|---|---|---|---|
| G-1 | 704-706 | Once per (server, epoch) per session; nothing without a signing key and a listed identity key. | `KeyManager::keep_for_myself` | diff |
| G-2 | 711-715 | Only to the proven identity key, with your PQ key if the account has one (a device that can't write for you sends nothing). | `KeyManager::keep_for_myself` | unit, port, diff |
| G-3 | 718 | Decided again: a w1 isn't replaced by a hybrid while the recovery key is stale. | `KeyManager::keep_for_myself` | unit |
| G-4 | 719-726 | Batches of 100; a batch isn't sent once the identity key listed for you changed. | `Action::KeepForMyself` (one per 100) + `KeyManager::own_record_changed` | unit |
| G-5 | 727-729 | A failure forgets the once-per-session mark. | `KeyManager::keep_failed` | unit |

## H. Keeping a server's keys healthy (maintain, backUp, holds)

| Id | secure.js | Rule | Rust | Tested |
|---|---|---|---|---|
| H-1 | 753 | While busy, a new state is looked at again afterwards (late wins). | `Session::busy`/`again` | diff |
| H-2 | 755 | Nothing for a server this device doesn't know. | `KeyManager::maintain` | diff |
| H-3 | 756 | Someone else is named key lead → wait (unless late). | `KeyManager::maintain` | diff |
| H-4 | 757 | Rotation due: `needsRotation` or no epoch, not on hold, and you may make a key (H-10). | `KeyManager::maintain` | diff |
| H-5 | 758-760 | Share due: no rotation due, you aren't held, someone missing who isn't you or held back, and you have the current key. | `KeyManager::maintain` | diff |
| H-6 | 761, 790-797 | Waiting for the lead with work to do: a backup step-in after LEAD_WAIT (rotate) or SHARE_WAIT (share), ×rank among the first two named backups, else after all of them plus up to 2 s. One timer per server. | `Action::ScheduleBackup` | diff |
| H-7 | 767-769 | Owed older keys: none while you're held; to ids the state lists, not you, not held back, and only those **your own rotation** left out (local record), for keys you hold that aren't read-only. | `KeyManager::maintain` + `State::deferred` | unit, port, diff |
| H-8 | 776-778 | Rotate, else share; then owed shares. | `KeyManager::maintain` | diff |
| H-9 | 780 | Failures are quiet for epoch/members/keys_unverified/limited. | `KeyManager::rotate_failed` | diff |
| H-10 | 800 `mayMakeKey` | Held yourself: only in a server nobody else is in. | `KeyManager::may_make_key` | port, diff |
| H-11 | 803-805 | `rotate_too_soon`/`rate_limited` → no rotation from here for 60 s. | `Session::holds` | diff |

## I. Wrapping for members (wrapFor) and rotating

| Id | secure.js | Rule | Rust | Tested |
|---|---|---|---|---|
| I-1 | 819-823 | Every recipient needs an identity key (`Missing encryption key`). | `KeyManager::wrap_for` | diff |
| I-2 | 824-828 | Every recipient must be trusted (`untrusted`, the whole batch fails). | `KeyManager::wrap_for` | diff |
| I-3 | 833-835 | Your own copy needs proven keys and goes to the proven identity key. | `KeyManager::wrap_for` | unit, port, diff |
| I-4 | 836-840 | PQ key per recipient (E): a refused one is deferred (left out); for yourself it fails. | `KeyManager::wrap_for` | unit, port, diff |
| I-5 | 841-842 | w2 with a verified PQ key, else w1; `pqs` lists the fingerprint (null for none) for others. | `KeyManager::wrap_for` | diff, E2E |
| I-6 | 851 | Not sent if the identity key listed for you is no longer the proven one. | `KeyManager::wrap_for` | unit |
| I-7 | 864-868 | Rotation: epoch = current + 1, a fresh key, to every member who isn't held back, with its key check. | `KeyManager::rotate` | diff, E2E |
| I-8 | 869-871 | `stale_keys` → refetch the others and try again in 500 ms; limited → hold 60 s. | `KeyManager::rotate_failed` | diff |
| I-9 | 874-876 | Accepted: keep the key, note whom it deferred (local record, at most 200 entries), take the new state. | `KeyManager::rotate_done` | unit, diff |
| I-10 | 879-888 `share` | Share the current key (or an owed one) with members not held back; nothing wrapped → nothing sent; `stale` → refetch and maintain in 500 ms. | `KeyManager::share` / `share_done` | diff |

## J. Ready to write (ready)

| Id | secure.js | Rule | Rust | Tested |
|---|---|---|---|---|
| J-1 | 894-898 | No current key and you may not make one: `unverified`. | `KeyManager::ready_step` | port, diff |
| J-2 | 899-917 | Up to 4 tries: current key → done; rotation due and allowed → rotate now (limited/epoch/members errors wait); else refresh and wait for a state (1.5 s). A rollback after the first try stops. | `KeyManager::ready_step` | diff |
| J-3 | 918-935 | Then: waiting for the seed → `need_password`; rolled back → `rollback`; else `no-key` (a newcomer's key on its way when `since.epoch > keyEpoch`). | `KeyManager::ready_error` | diff |
| J-4 | 940-944 `forceRotate` | Rotate now regardless of state. | `KeyManager::rotate` | unit |

## K. Reading channel messages, tags and backgrounds

| Id | secure.js | Rule | Rust | Tested |
|---|---|---|---|---|
| K-1 | 957-964 | No key for the epoch: pending; `pq` if this server waits for the seed; `before` if older than a held key (never arrives). | `KeyManager::group_key_for_reading` | unit, diff |
| K-2 | 966-976 | Signature checked against keysOf(author, 's', at); verified only for `now`/`pinned`; `keyNote` otherwise. | `KeyManager::verdict_for_signer` | unit, diff |
| K-3 | 986-991 `openLegacy` | A plaintext message is shown only from the news bot or a bot account, or when dated before E2EE began; never verified. | `KeyManager::legacy_allowed` | unit |
| K-4 | 1017-1020 | A decrypt that raced a new key is retried (generation). | `KeyManager::generation` | unit |
| K-5 | 1282-1296, 1342-1357 | Tags and backgrounds (group): same key lookup; only `now`/`pinned` signers count. | `KeyManager::group_key_for_reading`, `Trust::vouches` | unit |
| K-6 | 1298-1302, 1359-1363 | Tags and backgrounds (DM): only in a DM this device has, only with `now`/`pinned` keys. | `KeyManager::dm_keys`, `Trust::vouches` | unit |

## L. DMs

| Id | secure.js | Rule | Rust | Tested |
|---|---|---|---|---|
| L-1 | 1066-1088 `boundPeerId` | Who a DM is with is recorded on first sight and never changes (`untrusted` when the server names someone else); never yourself or nobody; a record another tab made wins. | `KeyManager::bound_peer` | unit, port, diff |
| L-2 | 1093-1102 `dmWith` | "Message X" opens only a conversation with exactly X, not with you, not one known with someone else; recorded at once. | `KeyManager::dm_with` | unit, port, diff |
| L-3 | 1103-1109 `dmPeer` | The bound peer must have an identity key. | `KeyManager::dm_peer` | diff |
| L-4 | 1112-1122 `writablePeer` | Not a deleted account; not while their key changed and isn't accepted. | `KeyManager::writable_peer` | port, diff |
| L-5 | 1134-1147 `encryptDm` | Format: d2 when neither side has PQ and the DM never went PQ; d3 when both do; refuse (`need_password` / `untrusted`) once the DM went PQ and either side is missing. | `dm::dm_write_format` (moved from cindrly-crypto) + `KeyManager::dm_write` | unit, port, diff |
| L-6 | 1148-1151 | Writing d3: own keys proven; an edit (`v > 0`) only marks the DM post-quantum; a new message dates it (its `ts`, else now). | `KeyManager::dm_written` | unit, diff |
| L-7 | 1156-1171 `openDm3` | Reading any d3 marks the DM post-quantum; only `now`/`pinned` keys date it; `now` from them pins their PQ key soon. | `KeyManager::dm3_read` | unit, diff |
| L-8 | 1129-1133 `tsOf`/`writtenAt` | A message's own `ts` (safe positive integer); an edit dates nothing. | `dm::ts_of`, `dm::written_at` | unit |
| L-9 | 1190-1195 `d2AfterPq` | A d2 from them dated more than 10 min after the DM went PQ is flagged. | `dm::d2_after_pq` (moved from cindrly-crypto) | unit, port, diff |
| L-10 | 1199-1205 `dmKeys` | The peer's identity keys by date (keysOf 'e'), after trust(). | `KeyManager::dm_keys` | diff |
| L-11 | 1224-1225 `openDm` | `noPq` only for others' d2; `keyNote` when not `now`. | `KeyManager::dm_read_flags` | unit, diff |
| L-12 | 1174-1187 `pinSoon` | After a `now` d3 from them, their listed PQ key is checked and pinned (batched). | `Action::CheckPqSoon` | unit |

## M. Calls

| Id | secure.js | Rule | Rust | Tested |
|---|---|---|---|---|
| M-1 | 1378-1383 `callPeer` | A 1-to-1 call's peer is the bound DM peer, nothing else. | `calls::call_peer` | unit, port, diff |
| M-2 | 1387-1395 `callRoom` | Only a DM this device has, or a voice channel of one of its servers. | `calls::call_room` | unit, port |
| M-3 | 1400-1407 `dmForCall` | A ring for an unknown DM: only the conversation the server answers for exactly that room and caller. | `KeyManager::dm_for_call` | unit |
| M-4 | 1410 `mayCall` | Known room; in a DM only with the bound peer. | `calls::may_call` | unit, port, diff |
| M-5 | 1422-1436 `checkSdp` | Ordered refusals: bad-signature (no sender, yourself, no SDP, no signature), not-in-dm, lookup-failed, no identity key (deleted vs no-key), key-changed, deleted, no pinned signing key, then the signature against the **pinned** signing key. | `KeyManager::check_sdp` | unit, port, diff |

## N. Session

| Id | secure.js | Rule | Rust | Tested |
|---|---|---|---|---|
| N-1 | 1439-1444 `reset` | Sign-out forgets every session record (keys, states, proofs, peers in memory). | `KeyManager::reset_session` | unit |

## O. e2ee.js stores secure.js decides with

| Id | e2ee.js | Rule | Rust | Tested |
|---|---|---|---|---|
| O-1 | 877-899 `judgePin`/`checkPin` | pin / fill / ok / changed (every branch, incl. deleted with no keys, a field left out, a non-canonical key). | `pins::judge_pin` | trust.json, diff |
| O-2 | 902-921 | When a change was first seen (local clock), kept until accepted. | `pins::PinStore::note_change_seen` | trust.json |
| O-3 | 924-940 `checkPins` | As checkPin per member, plus listPq. | `pins::PinStore::check_pins` | trust.json, diff |
| O-4 | 950-971 `listPq`/`notePqListed`/`pinPq` | PQ fingerprint noted beside the pinned identity key. | `pins` | trust.json |
| O-5 | 974-979 `pinOwnPq`/`ownPqPinned` | Your own PQ pin. | `State::own_pq_pin` | unit |
| O-6 | 983-1005 `dmPqSeen`/`noteDmPq`/`dmFirstAt`/`noteDmFirst`/`anyDmPq` | Per DM: went PQ, and the earliest trusted d3 time (only lowered). | `State::dm_pq` | unit, diff |
| O-7 | 1008-1011 `pinnedPq` | PQ pin counts beside the same identity key. | `pins::PinStore::pinned_pq` | trust.json |
| O-8 | 1025-1054 `pinnedUntil`/`acceptPin` | Cut-off for an old key, and accepting new keys (old keys kept with their cut-off, max 10, PQ pin kept for the same identity key). | `pins` | trust.json, diff |
| O-9 | 1060-1072 `noteDeferred`/`deferredHere` | Whom your own rotations left out, at most 200 (server, epoch) entries. | `State::deferred` | unit, diff |
| O-10 | 1074-1085 `retiredPins`/`pinnedKeys` | Replaced keys; old keys by date (+PIN_SKEW when by clock). | `pins` | trust.json |

## Not in cindrly-keys (and why)

| secure.js | What | Why |
|---|---|---|
| 20-46 `cleanPoll`, `cleanLook`, 99-115 `linksIn`/`bindIn`/`photoIn`, 974 `cleanFiles`/`cleanX` | Payload filters for display | Rendering/security filters: `cindrly-render` (M1/M4) and `cindrly-crypto::binding`. They don't decide trust. |
| 74-89 `callRefusedText`, `noSafetyNumbersText` | UI text | App strings (M4); the reasons they map are M-5's `why` values. |
| 543-554 `prefetchPq`, 856-858 `refreshUsers` | Batching requests | Network scheduling; the machine reports what it needs (`Need`) and the app fetches. |
| 735-742 `waitForState`, timers | Waiting | The app's event loop; the machine returns `ScheduleBackup` / `ReadyStep::Wait`. |
| 1238-1248 `decryptAttachment` | Legacy DM file keys | Which keys to try is L-10 (`dm_keys`); the decryption is cindrly-crypto. |
| 1372-1373 `sdpText`/`signSdp` | Signing an SDP | cindrly-crypto (`channel::voice_sdp_text`, `sign::sign`). |

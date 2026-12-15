// Differential traces for the key manager (milestone M2): the web client's REAL secure.js (and e2ee.js) runs as one
// signed-in device against a small fake server, over seeded random event sequences and hand-picked ones (one per
// POLICY.md rule group), and every decision it makes is written down. The Rust tests (cindrly-keys tests/diff.rs)
// replay each trace on cindrly_keys::KeyManager and must make the same decisions, event by event.
//   node keys-diff.mjs --random 500 --out <file>   500 seeded random sequences (CI; not committed: large)
//   node keys-diff.mjs --targeted --out <file>     the targeted sequences (committed as out/keys-diff.json)
//   node keys-diff.mjs --targeted --check          CI: today's secure.js gives the same targeted trace
// What is compared after each event (see tests/diff.rs): the epochs held and the one written with per server, which
// servers wait for the post-quantum seed, every request this device made (a rotation's epoch and to whom each copy
// went, in which format, with which key and post-quantum fingerprint, whom it deferred; shares; own copies; bad-key
// reports; key-state fetches), key-change warnings, keys-changed notices, the timers it set, ready()'s answer, and
// the stored pins, change-seen times, deferred members and own post-quantum pin.
// Nothing of secure.js or e2ee.js is changed. Stubs (only what Node lacks): localStorage (a Map), indexedDB (always
// fails: no stored seed, as a fresh browser), fetch (the fake server), setTimeout (timers are recorded and fired by a
// "tick" event; ready()'s 1.5 s wait fires once everything else is done), Math.random (0: backups' spread), Date.now.
import fs from 'node:fs';
import { createHash } from 'node:crypto';

const store = new Map();
globalThis.localStorage = { getItem: (k) => (store.has(k) ? store.get(k) : null), setItem: (k, v) => store.set(k, String(v)), removeItem: (k) => store.delete(k) };
let timers = []; // { ms, fn } set by secure.js, fired by 'tick'
let waits = []; // ready()'s waitForState timers: fired once the event is otherwise done
globalThis.setTimeout = (fn, ms) => { if (ms === 1500) waits.push(fn); else timers.push({ ms, fn }); return timers.length; };
globalThis.clearTimeout = () => {};
Math.random = () => 0;
console.warn = () => {}; // (secure.js's own notes on refused keys: the trace has the decisions)
let now = 1_800_000_000_000;
Date.now = () => now;

const { E, HEARTH, seeded, cryptoShim } = await import('./shim.mjs');
const { createSecure, mergeUser } = await import(HEARTH + 'public/js/secure.js');

// Work in flight: crypto.subtle calls and requests. The event is over once none is left after a macrotask turn.
let inflight = 0;
const counted = (p) => { inflight++; return Promise.resolve(p).finally(() => { inflight--; }); };
const baseSubtle = cryptoShim.subtle;
cryptoShim.subtle = new Proxy(baseSubtle, { get(t, prop) { const v = t[prop]; return typeof v === 'function' ? (...a) => counted(v.apply(t, a)) : v; } });
// (Counted as work in flight too, so an event isn't over while secure.js waits for it.)
globalThis.indexedDB = { open() { const r = { error: new Error('no IndexedDB here') }; inflight++; setImmediate(() => { inflight--; if (r.onerror) r.onerror(); }); return r; } };
async function drain(done) {
  for (let guard = 0; guard < 100000; guard++) {
    await new Promise((r) => setImmediate(r));
    if (inflight) continue;
    await new Promise((r) => setImmediate(r));
    if (inflight) continue;
    if (waits.length) { const w = waits; waits = []; w.forEach((f) => f()); continue; }
    if (done()) return;
  }
  throw new Error('never settled');
}

const args = process.argv.slice(2);
const opt = (name, d) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : d; };
const group = JSON.parse(fs.readFileSync(new URL('./out/group.json', import.meta.url), 'utf8'));
const b64 = (u) => Buffer.from(u).toString('base64');
const unb64 = (s) => new Uint8Array(Buffer.from(s, 'base64'));
const ME = 'bob';

// ---------------------------------------------------------------- people
// bob (this device), alice, carol: the M1 fixture people (vectors/out/group.json); dave (no post-quantum key), the
// replacement keys after a password reset (alice2, carol2, dave2) and mallory's signing key (forgeries): made here.
const ECDH = { name: 'ECDH', namedCurve: 'P-256' };
const ECDSA = { name: 'ECDSA', namedCurve: 'P-256' };
const people = {};
async function fixture(name) {
  const p = group.people[name];
  return { id: p.id, publicKey: p.publicKey, signPublicKey: p.signPublicKey, pkcs8: p.pkcs8, signPkcs8: p.signPkcs8, pqSeed: p.pqSeed, pqPublicKey: p.pqPublicKey,
    priv: await crypto.subtle.importKey('pkcs8', unb64(p.pkcs8), ECDH, false, ['deriveBits']),
    sign: await crypto.subtle.importKey('pkcs8', unb64(p.signPkcs8), ECDSA, true, ['sign']) };
}
{
  const rng = seeded('keys-diff people v1');
  for (const n of ['bob', 'alice', 'carol']) people[n] = await fixture(n);
  for (const n of ['dave', 'alice2', 'carol2', 'dave2', 'mallory']) {
    const e = await rng.p256('ECDH');
    const s = await rng.p256('ECDSA');
    people[n] = { id: n.replace(/2$/, ''), publicKey: e.spki, signPublicKey: s.spki, pkcs8: e.pkcs8, signPkcs8: s.pkcs8, priv: e.privateKey, sign: s.privateKey };
  }
  // alice2 and carol2 keep their post-quantum key (published again, signed by the new signing key); dave2 has none.
  for (const n of ['alice2', 'carol2']) { people[n].pqSeed = people[n.slice(0, -1)].pqSeed; people[n].pqPublicKey = people[n.slice(0, -1)].pqPublicKey; }
  for (const p of Object.values(people)) p.fp = p.pqPublicKey ? await E.pqFingerprint(p.pqPublicKey) : null;
}
const bob = people.bob;

// ---------------------------------------------------------------- a seeded choice
function prng(seed) {
  let a = seed >>> 0;
  const next = () => { a = (a + 0x6d2b79f5) >>> 0; let t = a; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
  return { next, int: (n) => Math.floor(next() * n), pick: (xs) => xs[Math.floor(next() * xs.length)], chance: (p) => next() < p };
}

// ---------------------------------------------------------------- one sequence
async function runSequence(name, seed, script) {
  store.clear();
  E.clearCaches();
  timers = []; waits = [];
  now = 1_800_000_000_000;
  seeded(`keys-diff ${name}`);
  const r = prng(seed);
  // The fake server.
  const dir = {}; // id -> the record GET /users/:id answers
  const pqDir = {}; // id -> the record GET /users/:id/pq-key answers
  const who = {}; // id -> the people[] entry whose keys they have now
  const servers = {}; // sid -> model
  let refuse = null; // the error code the next rotation of this device gets
  let reqs = []; // this event's requests, summarised
  let responses = {}; // 'METHOD path' -> [answers, in order] (for the Rust replay)
  const warnings = [];
  const keysChanged = [];
  let pwNeeds = [];
  const S = { me: null, users: {}, servers: [], dms: [], privateKey: bob.priv, signKey: null, pqSeed: null };

  async function setPerson(id, p, { pq = !!p.pqPublicKey, pastKeys = null } = {}) {
    who[id] = p;
    dir[id] = { id, username: id, publicKey: p.publicKey, signPublicKey: p.signPublicKey, ...(pq ? { pq: p.fp } : {}), ...(pastKeys ? { pastKeys } : {}) };
    pqDir[id] = pq ? { publicKey: p.publicKey, pqPublicKey: p.pqPublicKey, pqSig: await E.signPqKey(p.sign, id, p.publicKey, p.pqPublicKey) } : null;
  }

  const ref = (sid, epoch, uid) => `${sid}|${epoch}|${uid}`;
  function stateFor(sid, templ) {
    const m = servers[sid];
    const keys = [];
    for (const [e, ws] of Object.entries(m.wraps).sort((a, b) => a[0] - b[0])) {
      const w = ws[ME];
      if (!w) continue;
      keys.push({ epoch: Number(e), wrapped: templ && w.mine ? { $mine: ref(sid, e, ME) } : w.wrapped, wrapperId: w.wrapperId, check: templ && w.mineCheck ? { $check: `${sid}|${e}` } : w.check, createdAt: w.createdAt });
    }
    for (const x of m.extra || []) keys.push(x); // offered keys the server shouldn't have (future epochs)
    const missing = m.keyEpoch ? m.members.filter((id) => !(m.held || []).includes(id) && !(m.wraps[m.keyEpoch] || {})[id]) : [];
    const owed = Object.fromEntries(Object.entries(m.owed).filter(([, ids]) => ids.length));
    return { serverId: sid, keyEpoch: m.keyEpoch, needsRotation: m.needsRotation, keys, keyLead: m.lead, keyBackups: m.backups, missing,
      ...(m.held ? { held: m.held } : {}), ...(Object.keys(owed).length ? { owed } : {}), ...(m.since ? { since: { epoch: m.since } } : {}) };
  }
  const answer = (key, a) => { (responses[key] = responses[key] || []).push(a); };
  const fmts = (wraps) => Object.fromEntries(Object.entries(wraps).map(([u, w]) => [u, E.wrapFormat(w)]));
  async function serve(method, path, body) {
    const key = `${method} ${path}`;
    let m;
    if (method === 'GET' && (m = path.match(/^\/users\/([^/]+)$/))) return dir[m[1]] ? [200, dir[m[1]]] : [404, { error: 'no', code: 'not_found' }];
    if (method === 'GET' && (m = path.match(/^\/users\/([^/]+)\/pq-key$/))) return pqDir[m[1]] ? [200, pqDir[m[1]]] : [404, { error: 'no', code: 'not_found' }];
    if (method === 'POST' && path === '/users/pq-keys') return [200, { keys: Object.fromEntries(body.ids.filter((id) => pqDir[id]).map((id) => [id, pqDir[id]])) }];
    if (!(m = path.match(/^\/servers\/([^/]+)\/keys(?:\/(rotate|share|self|bad))?$/)) || !servers[m[1]]) return [404, { error: 'no', code: 'not_found' }];
    const sid = m[1];
    const srv = servers[sid];
    const what = m[2] || 'state';
    if (what === 'state') {
      reqs.push({ req: 'state', sid });
      answer(key, stateFor(sid, true));
      return [200, stateFor(sid, false)];
    }
    if (what === 'bad') { reqs.push({ req: 'bad', sid, epoch: body.epoch }); answer(key, {}); return [200, {}]; }
    if (what === 'self') {
      reqs.push({ req: 'self', sid, epochs: fmts(body.wraps) });
      for (const [e, w] of Object.entries(body.wraps)) { srv.wraps[e] = srv.wraps[e] || {}; srv.wraps[e][ME] = { ...(srv.wraps[e][ME] || {}), wrapped: w, wrapperId: ME, mine: true, createdAt: now }; }
      answer(key, {});
      return [200, {}];
    }
    if (what === 'share') {
      reqs.push({ req: 'share', sid, epoch: body.epoch, to: fmts(body.wraps), pubs: body.pubs, pqs: body.pqs });
      const ws = srv.wraps[body.epoch] = srv.wraps[body.epoch] || {};
      for (const [u, w] of Object.entries(body.wraps)) if (!ws[u]) ws[u] = { wrapped: w, wrapperId: ME, check: (Object.values(ws)[0] || {}).check, createdAt: now };
      if (srv.owed[body.epoch]) srv.owed[body.epoch] = srv.owed[body.epoch].filter((u) => !body.wraps[u]);
      answer(key, { stale: [] });
      return [200, { stale: [] }];
    }
    // rotate
    reqs.push({ req: 'rotate', sid, epoch: body.epoch, to: fmts(body.wraps), pubs: body.pubs, pqs: body.pqs, deferred: [...body.deferred].sort() });
    let code = null;
    if (refuse) { code = refuse; refuse = null; }
    else if (body.epoch !== srv.keyEpoch + 1) code = 'epoch';
    else if (srv.members.some((u) => !(srv.held || []).includes(u) && !body.wraps[u] && !body.deferred.includes(u))) code = 'members';
    if (code) {
      answer(key, { error: code });
      return [code === 'rate_limited' ? 429 : 409, { error: code, code }];
    }
    srv.keyEpoch = body.epoch;
    srv.needsRotation = false;
    srv.wraps[body.epoch] = Object.fromEntries(Object.entries(body.wraps).map(([u, w]) => [u, { wrapped: w, wrapperId: ME, check: body.check, mine: u === ME, mineCheck: true, createdAt: now }]));
    if (body.deferred.length) srv.owed[body.epoch] = [...body.deferred];
    srv.since = null;
    answer(key, { state: stateFor(sid, true) });
    return [200, stateFor(sid, false)];
  }
  globalThis.fetch = async (url, opts = {}) => {
    const path = String(url).replace(/^\/api/, '');
    const [status, body] = await serve(opts.method || 'GET', path, opts.body ? JSON.parse(opts.body) : null);
    return counted(Promise.resolve(new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json' } })));
  };

  // ---- setup
  const meMode = script.meMode || r.pick(['seed', 'seed', 'seed', 'none', 'noSeed', 'stale']);
  const mePq = meMode !== 'none';
  await setPerson(ME, bob, { pq: mePq });
  for (const n of ['alice', 'carol', 'dave']) await setPerson(n, people[n]);
  // A channel webhook's bot account (no keys), which this device never loads unless a post of it needs judging.
  dir.hook = { id: 'hook', username: 'hook', bot: true };
  const me = { id: ME, username: ME, publicKey: bob.publicKey, signPublicKey: bob.signPublicKey,
    ...(mePq ? { pqPublicKey: bob.pqPublicKey, pqSig: pqDir[ME].pqSig } : {}), ...(meMode === 'stale' ? { hasRecovery: true, recoveryStale: true } : {}) };
  S.me = me;
  S.signKey = bob.sign;
  S.pqSeed = meMode === 'none' || meMode === 'noSeed' ? null : unb64(bob.pqSeed);
  const hooks = { onKeyWarning: (u) => warnings.push(u.id), onKeysChanged: (sid, added, heldChanged) => keysChanged.push([sid, added, heldChanged]), onNeedPassword: (w) => pwNeeds.push(w) };
  let sec = createSecure({ S, ...hooks });

  const trace = { name, seed, meMode, me, events: [] };
  const appServers = () => Object.values(servers).map((m) => ({ id: m.id, memberIds: [...m.appMembers], channels: [{ id: `v-${m.id}`, type: 'voice' }, { id: `c-${m.id}`, type: 'text' }] }));
  // DMs: one with each of the others, as the server lists them (a relabel names someone else for one).
  let dms = ['alice', 'carol', 'dave'].map((u) => ({ id: `d-${u}`, userId: u }));
  const pushDms = () => step({ ev: 'dms', dms }, async () => { S.dms = dms.map((d) => ({ ...d })); });
  const syncServers = () => { S.servers = appServers(); };

  async function step(ev, run) {
    if (process.env.KD_DEBUG) process.stderr.write(`${name} ${JSON.stringify(ev).slice(0, 120)}\n`);
    reqs = []; responses = {}; warnings.length = 0; keysChanged.length = 0; pwNeeds = [];
    const dirBefore = JSON.stringify([dir, pqDir]);
    ev.now = now;
    let out = null;
    let finished = false;
    Promise.resolve().then(run).then((v) => { out = v === undefined ? null : v; }, (e) => { out = { error: e.code || 'error' }; }).finally(() => { finished = true; });
    await drain(() => finished);
    const obs = {
      held: Object.fromEntries(Object.keys(servers).sort().map((sid) => [sid, sec.heldEpochs(sid).sort((a, b) => a - b)])),
      cur: Object.fromEntries(Object.keys(servers).sort().map((sid) => [sid, (sec.currentKey(sid) || { epoch: null }).epoch])),
      waitingPq: Object.keys(servers).sort().filter((sid) => sec.waitingForPq(sid)),
      reqs: reqs.map((x) => JSON.stringify(x)).sort().map((x) => JSON.parse(x)),
      warnings: [...warnings].sort(),
      keysChanged: keysChanged.map((x) => JSON.stringify(x)).sort().map((x) => JSON.parse(x)),
      timers: timers.map((t) => t.ms).sort((a, b) => a - b),
      needPassword: pwNeeds,
      pins: JSON.parse(store.get(`hearth.pins.${ME}`) || '{}'),
      seen: JSON.parse(store.get(`hearth.pinseen.${ME}`) || '{}'),
      deferred: JSON.parse(store.get(`hearth.deferred.${ME}`) || '{}'),
      pqSelf: store.get(`hearth.pqself.${ME}`) || null,
      dmPq: JSON.parse(store.get(`hearth.dmpq.${ME}`) || '{}'),
      dmPeers: JSON.parse(store.get(`hearth.dmpeers.${ME}`) || '{}'),
      out,
    };
    if (JSON.stringify([dir, pqDir]) !== dirBefore || !trace.events.length) { ev.dir = JSON.parse(JSON.stringify(dir)); ev.pqDir = JSON.parse(JSON.stringify(pqDir)); }
    ev.responses = responses;
    ev.obs = obs;
    trace.events.push(ev);
  }

  // ---- the fake server's moves
  function newServer(sid, members) {
    servers[sid] = { id: sid, members: [...members], appMembers: [...members], keyEpoch: 0, needsRotation: false, lead: null, backups: [], held: null, owed: {}, since: null, wraps: {}, raws: {}, extra: [] };
  }
  // Someone else makes epoch keyEpoch + 1 (or offers a key they shouldn't: see variant), wrapped for every member.
  async function otherKey(sid, from, variant = 'ok', epochOver = null) {
    const m = servers[sid];
    const epoch = epochOver ?? m.keyEpoch + 1;
    const raw = epochOver != null && m.raws[epochOver] ? m.raws[epochOver] : E.newGroupKey();
    const p = variant === 'badSig' ? { ...who[from], sign: people.mallory.sign } : who[from];
    let check = await E.keyCheck(raw, sid, epoch);
    if (variant === 'badCheck') check = check.slice(0, -4) + (check.endsWith('AAA=') ? 'BBB=' : 'AAA=');
    const forMe = m.members.includes(ME) && !(m.held || []).includes(ME) && variant !== 'noMe';
    const myPq = variant === 'w1' || !dir[ME].pq ? null : bob.pqPublicKey;
    const wrapped = forMe ? await E.wrapGroupKey({ raw, serverId: sid, epoch, recipientId: ME, recipientPub: bob.publicKey, recipientPq: myPq, wrapperId: from, signKey: p.sign }) : null;
    const entry = { wrapped, wrapperId: from, check, createdAt: now };
    if (variant === 'future') { if (wrapped) m.extra.push({ epoch, ...entry }); return; }
    m.raws[epoch] = raw;
    m.wraps[epoch] = m.wraps[epoch] || {};
    for (const u of m.members) if (u !== ME && !(m.held || []).includes(u)) m.wraps[epoch][u] = { wrapped: 'x', wrapperId: from, check, createdAt: now };
    if (wrapped) m.wraps[epoch][ME] = entry;
    if (epochOver == null) { m.keyEpoch = epoch; m.needsRotation = false; m.since = null; }
  }
  const push = (sid) => step({ ev: 'state', sid, state: stateFor(sid, true) }, () => sec.applyState(stateFor(sid, false)));
  const pushServers = () => step({ ev: 'servers', servers: appServers() }, async () => { syncServers(); });
  const userPush = (id) => step({ ev: 'user', user: dir[id] }, async () => { S.users[id] = mergeUser(S.users[id], dir[id]); });
  const others = (sid) => servers[sid].members.filter((u) => u !== ME);
  const outsiders = (sid) => ['alice', 'carol', 'dave'].filter((u) => !servers[sid].members.includes(u));

  const moves = {
    async state(sid) { await push(sid); },
    async otherRotate(sid, from = r.pick(others(sid)), variant = r.pick(['ok', 'ok', 'ok', 'w1', 'badCheck', 'badSig', 'noMe', 'future'])) {
      if (!from) return moves.state(sid);
      await otherKey(sid, from, variant);
      await push(sid);
    },
    async history(sid, from = r.pick(others(sid)), variant = r.pick(['ok', 'badCheck', 'badSig'])) {
      const m = servers[sid];
      if (!from || m.keyEpoch < 2) return moves.state(sid);
      const e = 1 + r.int(m.keyEpoch - 1);
      if (m.wraps[e] && m.wraps[e][ME] && m.wraps[e][ME].mine) return moves.state(sid);
      await otherKey(sid, from, variant, e);
      await push(sid);
    },
    async kick(sid, x = r.pick(others(sid))) {
      const m = servers[sid];
      if (!x) return moves.state(sid);
      m.members = m.members.filter((u) => u !== x);
      m.appMembers = [...m.members];
      if (m.keyEpoch) m.needsRotation = true;
      m.lead = r.pick([null, ME, ...others(sid)]);
      m.backups = m.members.filter((u) => u !== m.lead).slice(0, 2);
      await pushServers();
      await push(sid);
    },
    async join(sid, x = r.pick(outsiders(sid)), withSince = r.chance(0.2)) {
      const m = servers[sid];
      if (!x) return moves.state(sid);
      m.members.push(x);
      m.appMembers = [...m.members];
      if (withSince && m.keyEpoch) { m.needsRotation = true; m.since = m.keyEpoch + 1; }
      m.lead = r.pick([null, ME, ...others(sid)]);
      m.backups = m.members.filter((u) => u !== m.lead).slice(0, 2);
      await pushServers();
      await push(sid);
    },
    async hold(sid, x = r.pick(servers[sid].members)) {
      const m = servers[sid];
      const h = new Set(m.held || []);
      if (h.has(x)) h.delete(x); else h.add(x);
      m.held = r.chance(0.15) ? null : [...h].sort();
      await push(sid);
    },
    async lead(sid, x = r.pick([null, ...servers[sid].members])) {
      const m = servers[sid];
      m.lead = x;
      m.backups = r.chance(0.5) ? m.members.filter((u) => u !== x).slice(0, 2) : [];
      await push(sid);
    },
    // F-1: an older epoch than one held, or one that is no epoch at all (-1: secure.js compares the raw value).
    async rollback(sid, how = r.pick(['older', 'older', 'negative'])) {
      const m = servers[sid];
      if (m.keyEpoch < 2) return moves.state(sid);
      const over = how === 'negative' ? { keyEpoch: -1, needsRotation: false } : { keyEpoch: m.keyEpoch - 1 };
      await step({ ev: 'state', sid, state: { ...stateFor(sid, true), ...over } }, () => sec.applyState({ ...stateFor(sid, false), ...over }));
    },
    async owedFor(sid, x = r.pick(others(sid))) {
      const m = servers[sid];
      if (!x || !m.keyEpoch) return moves.state(sid);
      const e = 1 + r.int(m.keyEpoch);
      m.owed[e] = [...new Set([...(m.owed[e] || []), x])];
      await push(sid);
    },
    async keyChange(x = r.pick(['alice', 'carol', 'dave']), andPush = r.chance(0.6)) {
      if (who[x] !== people[x]) return moves.tick();
      const old = people[x];
      await step({ ev: 'directory' }, () => setPerson(x, people[x + '2'], { pastKeys: [{ publicKey: old.publicKey, signPublicKey: old.signPublicKey, retiredAt: now - 1000 }] }));
      if (andPush) await userPush(x);
    },
    async pqBreak(x = r.pick(['alice', 'carol']), how = r.pick(['unlisted', 'badSig'])) {
      if (!dir[x].pq) return moves.tick();
      await step({ ev: 'directory' }, async () => {
        if (how === 'unlisted') { const { pq, ...rest } = dir[x]; dir[x] = rest; pqDir[x] = null; }
        else pqDir[x] = { ...pqDir[x], pqSig: await E.signPqKey(people.mallory.sign, x, dir[x].publicKey, pqDir[x].pqPublicKey) };
      });
      if (r.chance(0.6)) await userPush(x);
    },
    async user(x = r.pick(['alice', 'carol', 'dave'])) { await userPush(x); },
    async accept(x = r.pick(['alice', 'carol', 'dave'])) { await step({ ev: 'accept', id: x, user: S.users[x] || dir[x] }, async () => sec.acceptKeys(S.users[x] || dir[x])); },
    async tick() {
      await step({ ev: 'tick' }, async () => { const t = timers; timers = []; for (const x of t) x.fn(); });
    },
    async ready(sid) { await step({ ev: 'ready', sid }, async () => ({ epoch: (await sec.ready(sid)).epoch })); },
    async refuse(code = r.pick(['rotate_too_soon', 'rate_limited', 'stale_keys', 'epoch', 'members'])) { refuse = code; await step({ ev: 'tick' }, async () => { const t = timers; timers = []; for (const x of t) x.fn(); }); },
    // L: writing a DM (a new message, or an edit: v), and opening one they wrote (d2 or d3, with their current keys or
    // the ones from before a reset, dated now or long after the DM went post-quantum).
    async dmWrite(peer = r.pick(['alice', 'carol', 'dave']), edit = r.chance(0.2)) {
      const payload = edit ? { t: 'edited', v: 1, ts: now - 5000 } : { t: 'hi', ts: now };
      await step({ ev: 'dmWrite', dmId: `d-${peer}`, payload }, async () => {
        // (Errors without one of secure.js's codes, e.g. a failed lookup's not_found, are all just errors.)
        try {
          const text = await sec.encryptDm(`d-${peer}`, payload);
          return { format: text.split(':', 1)[0] };
        } catch (e) { return { error: ['untrusted', 'need_password', 'own_key_mismatch'].includes(e.code) ? e.code : 'error' }; }
      });
    },
    async dmOpen(peer = r.pick(['alice', 'carol', 'dave']), how = r.pick(['d2', 'd2', 'd3', 'd3', 'old', 'late', 'd2late']), at = now) {
      const p = how === 'old' ? people[peer] : who[peer];
      const payload = { t: `from ${peer}`, ts: how === 'late' || how === 'd2late' ? now + 3600000 : now };
      let text;
      if ((how === 'd3' || how === 'late') && p.pqPublicKey && dir[ME].pq) {
        text = await E.encryptDm3({ dmId: `d-${peer}`, authorId: peer, myPriv: p.priv, myPub: p.publicKey, myPq: p.pqPublicKey, peerId: ME, peerPub: bob.publicKey, peerPq: bob.pqPublicKey, payload });
      } else text = await E.encryptDm({ myPriv: p.priv, theirPub: bob.publicKey, dmId: `d-${peer}`, authorId: peer, payload });
      await step({ ev: 'dmOpen', dmId: `d-${peer}`, authorId: peer, text, at }, async () => {
        const msg = { dmId: `d-${peer}`, authorId: peer, ciphertext: text, createdAt: at };
        await sec.decryptDmMessage(msg);
        const o = msg.dec;
        return o.pending ? { pending: true } : o.error ? { error: true } : { t: o.t, legacy: o.legacyFormat, noPq: !!o.noPq, keyNote: o.keyNote || null };
      });
    },
    async dmRelabel(dmId = r.pick(dms.map((d) => d.id)), to = r.pick(['alice', 'carol', 'dave', ME])) {
      dms = dms.map((d) => (d.id === dmId ? { ...d, userId: to } : d));
      await pushDms();
    },
    // K: a channel message someone wrote, at an epoch the server made (or one never handed out), signed by them (their
    // current keys, the ones from before a reset, or a forger's).
    async msg(sid, author = r.pick(servers[sid].members.filter((u) => u !== ME)), how = r.pick(['ok', 'ok', 'old', 'forged', 'unknown'])) {
      const m = servers[sid];
      const epochs = Object.keys(m.raws).map(Number);
      if (!author || !epochs.length) return moves.tick();
      const e = how === 'unknown' ? Math.max(...epochs, m.keyEpoch) + 1 : r.pick(epochs);
      const raw = how === 'unknown' ? E.newGroupKey() : m.raws[e];
      const signKey = how === 'forged' ? people.mallory.sign : how === 'old' ? people[author].sign : who[author].sign;
      const text = await E.encryptGroup({ raw, serverId: sid, channelId: `c-${sid}`, epoch: e, authorId: author, signKey, payload: { t: `in ${sid}` } });
      const at = now - r.int(3) * 1000;
      await step({ ev: 'msg', sid, channelId: `c-${sid}`, authorId: author, text, at }, async () => {
        const msg = { serverId: sid, channelId: `c-${sid}`, authorId: author, ciphertext: text, createdAt: at };
        await sec.decryptChannelMessage(msg);
        const o = msg.dec;
        return o.pending ? { pending: true, pq: !!o.pq, before: !!o.before } : o.error ? { error: true } : { t: o.t, verified: o.verified, keyNote: o.keyNote || null };
      });
    },
    // M: a call handshake: in a DM or a voice channel (or a text channel), signed by them, a forger, or nobody.
    async sdp(from = r.pick(['alice', 'carol', 'dave', ME]), room = r.pick(['dm', 'dm', 'voice', 'text', 'nowhere']), how = r.pick(['ok', 'ok', 'forged', 'none'])) {
      const sid = r.pick(Object.keys(servers));
      const rm = room.startsWith('dm:') ? room : room === 'dm' ? `dm:${r.pick(dms.map((d) => d.id))}` : room === 'voice' ? `v-${sid}` : room === 'text' ? `c-${sid}` : 'x-nowhere';
      const desc = { type: r.pick(['offer', 'answer']), sdp: `v=0 ${r.int(1000)}` };
      const p = who[from] || bob;
      const sig = how === 'none' ? '' : await E.sign(how === 'forged' ? people.mallory.sign : p.sign, `hearth-voice|${rm}|${from}|${ME}|${desc.type}|${desc.sdp}`);
      await step({ ev: 'sdp', room: rm, from, kind: desc.type, sdp: desc.sdp, sig }, () => sec.checkSdp(rm, from, desc, sig));
    },
    // A-5: the server pushes a record of you (user:update): app.js setUser drops your keys from it and merges the
    // rest into S.me. publicUser's shape has no pqPublicKey, pqSig, hasRecovery or recoveryStale; it may name keys
    // the server chose ('swap'), or change the recovery marks ('marks').
    async selfPush(how = r.pick(['plain', 'swap', 'marks'])) {
      const u = { id: ME, username: 'bob', publicKey: bob.publicKey, signPublicKey: bob.signPublicKey, ...(dir[ME].pq ? { pq: dir[ME].pq } : {}) };
      if (how === 'swap') { u.publicKey = people.mallory.publicKey; u.signPublicKey = people.mallory.signPublicKey; u.pqPublicKey = people.alice.pqPublicKey; u.pqSig = 'AAAA'; }
      if (how === 'marks') { u.hasRecovery = true; u.recoveryStale = r.chance(0.5); }
      await step({ ev: 'self', user: u }, async () => {
        const rest = { ...u };
        for (const k of ['publicKey', 'signPublicKey', 'pqPublicKey', 'pqSig']) delete rest[k];
        S.users[ME] = mergeUser(S.users[ME], { ...rest, publicKey: S.me.publicKey, signPublicKey: S.me.signPublicKey });
        S.me = mergeUser(S.me, rest);
      });
    },
    // The app restarts: secure.js starts again with what localStorage kept (and S.me as it is), nothing in memory.
    async restart() {
      await step({ ev: 'restart' }, async () => {
        timers = [];
        S.users = {};
        syncServers();
        S.dms = dms.map((d) => ({ ...d }));
        sec = createSecure({ S, ...hooks });
      });
    },
    // K-3/K-7: a plaintext post (or one a reply quotes): from a webhook's bot account this device never loaded, a
    // member who isn't a bot, or the news bot; marked as a bot's or not; dated before or after encryption began.
    async legacy(sid, author = r.pick(['hook', 'hook', 'alice', 'newsbot00000000000001']), bot = r.chance(0.8), late = r.chance(0.7), reply = r.chance(0.3)) {
      const at = late ? now : now - 3600000;
      await step({ ev: 'legacy', authorId: author, bot, at }, async () => {
        const plain = { authorId: author, bot, createdAt: at, content: 'plain', legacy: true };
        const msg = reply
          ? { serverId: sid, channelId: `c-${sid}`, authorId: 'alice', ciphertext: 'c2:x', createdAt: now, reply: { ...plain, legacy: undefined } }
          : { serverId: sid, channelId: `c-${sid}`, ...plain };
        await sec.decryptChannelMessage(msg);
        const o = reply ? msg.reply.dec : msg.dec;
        return { shown: !o.error };
      });
    },
    async wait(ms = r.pick([1000, 30000, 61000])) { now += ms; await step({ ev: 'tick' }, async () => { const t = timers; timers = []; for (const x of t) x.fn(); }); },
  };

  // ---- the script
  await step({ ev: 'start' }, async () => {});
  for (const s of script.servers || [['s1', ['bob', 'alice', 'carol']]]) newServer(s[0], s[1]);
  await pushServers();
  await pushDms();
  for (const id of script.known || ['alice', 'carol', 'dave']) await userPush(id);
  // K-3: when this device first heard the server switched on end-to-end encryption.
  await step({ ev: 'e2ee', at: now - 60000 }, async () => { S.e2eeSince = now - 60000; });
  if (script.moves) {
    for (const [mv, ...a] of script.moves) {
      if (typeof mv === 'function') await mv({ servers, dir, people, now: () => now, setNow: (t) => { now = t; } });
      else await moves[mv](...a);
    }
  } else {
    const sids = Object.keys(servers);
    if (r.chance(0.7)) for (const sid of sids) { const f = r.pick(others(sid)); if (f) await otherKey(sid, f, r.chance(0.8) ? 'ok' : 'w1'); }
    for (const sid of sids) await push(sid);
    const n = 8 + r.int(14);
    const weights = [['otherRotate', 4], ['kick', 3], ['join', 3], ['hold', 2], ['lead', 2], ['rollback', 1], ['owedFor', 1], ['history', 1], ['keyChange', 2], ['pqBreak', 1], ['user', 2], ['accept', 2], ['tick', 3], ['ready', 3], ['refuse', 1], ['wait', 1], ['state', 1], ['dmWrite', 3], ['dmOpen', 3], ['dmRelabel', 1], ['msg', 3], ['sdp', 2], ['selfPush', 1], ['restart', 1], ['legacy', 1]];
    const total = weights.reduce((a, [, w]) => a + w, 0);
    for (let i = 0; i < n; i++) {
      let x = r.int(total);
      const [mv] = weights.find(([, w]) => (x -= w) < 0);
      const sid = r.pick(sids);
      if (['otherRotate', 'kick', 'join', 'hold', 'lead', 'rollback', 'owedFor', 'history', 'ready', 'state', 'msg', 'legacy'].includes(mv)) await moves[mv](sid);
      else await moves[mv]();
    }
  }
  return trace;
}

// ---------------------------------------------------------------- targeted sequences (POLICY.md rule groups)
const T = [
  // F/H/I: someone is kicked; this device is the lead and rotates: new epoch, w2 to the remaining members, signed.
  ['kick-rotate-lead', { meMode: 'seed', moves: [['otherRotate', 's1', 'alice', 'ok'], ['kick', 's1', 'carol'], ['lead', 's1', 'bob'], ['ready', 's1']] }],
  // H-6: not the lead: a backup timer, then the rotation once it fires.
  ['kick-backup', { meMode: 'seed', servers: [['s1', ['bob', 'alice', 'carol', 'dave']]], moves: [['otherRotate', 's1', 'alice', 'ok'], ['kick', 's1', 'dave'], ['lead', 's1', 'alice'], ['tick'], ['ready', 's1']] }],
  // F-5..F-16: the refusals (future epoch, non-member, bad signature, bad key check) and reports.
  ['refusals', { meMode: 'seed', servers: [['s1', ['bob', 'alice', 'carol']]], known: ['alice', 'carol'], moves: [['otherRotate', 's1', 'alice', 'future'], ['otherRotate', 's1', 'alice', 'badSig'], ['otherRotate', 's1', 'carol', 'badCheck'], ['otherRotate', 's1', 'alice', 'ok'], ['history', 's1', 'carol', 'badCheck']] }],
  ['non-member-sharer', { meMode: 'seed', servers: [['s1', ['bob', 'alice', 'dave']]], moves: [['otherRotate', 's1', 'dave', 'ok'], ['kick', 's1', 'dave'], ['lead', 's1', null], ['state', 's1']] }],
  // F-1/J-3: a rolled back server.
  ['rollback', { meMode: 'seed', moves: [['otherRotate', 's1', 'alice', 'ok'], ['otherRotate', 's1', 'carol', 'ok'], ['rollback', 's1'], ['ready', 's1']] }],
  // B-6/I-3: a key change: warning, wraps refused until accepted, then the rotation goes through.
  ['key-change', { meMode: 'seed', moves: [['otherRotate', 's1', 'alice', 'ok'], ['keyChange', 'carol', true], ['kick', 's1', 'alice'], ['lead', 's1', 'bob'], ['ready', 's1'], ['accept', 'carol'], ['ready', 's1']] }],
  // E-3/I-5: a post-quantum key that doesn't check out: deferred, owed later.
  ['pq-deferred', { meMode: 'seed', servers: [['s1', ['bob', 'alice', 'carol', 'dave']]], moves: [['otherRotate', 's1', 'alice', 'ok'], ['pqBreak', 'carol', 'badSig'], ['user', 'carol'], ['kick', 's1', 'dave'], ['lead', 's1', 'bob'], ['ready', 's1'], ['state', 's1']] }],
  // D: this device has no seed (read-only): it waits for it, never writes a copy nor a key.
  ['no-seed', { meMode: 'noSeed', moves: [['otherRotate', 's1', 'alice', 'ok'], ['kick', 's1', 'carol'], ['lead', 's1', 'bob'], ['ready', 's1']] }],
  ['p256-only', { meMode: 'none', moves: [['otherRotate', 's1', 'alice', 'w1'], ['kick', 's1', 'carol'], ['lead', 's1', 'bob'], ['ready', 's1']] }],
  // G-3: a stale recovery key keeps w1 copies as they are.
  ['stale-recovery', { meMode: 'stale', moves: [['otherRotate', 's1', 'alice', 'w1'], ['otherRotate', 's1', 'alice', 'ok']] }],
  // B-4/H-10/J-1: held members.
  ['held', { meMode: 'seed', servers: [['s1', ['bob', 'alice', 'carol']]], moves: [['otherRotate', 's1', 'alice', 'ok'], ['hold', 's1', 'carol'], ['kick', 's1', 'alice'], ['lead', 's1', 'bob'], ['ready', 's1'], ['hold', 's1', 'bob'], ['otherRotate', 's1', 'carol', 'ok'], ['ready', 's1']] }],
  // H-3/I-10: a newcomer gets the current key.
  ['join-share', { meMode: 'seed', moves: [['otherRotate', 's1', 'alice', 'ok'], ['join', 's1', 'dave', false], ['lead', 's1', 'bob'], ['state', 's1']] }],
  // I-8: refusals of this device's rotation (hold for a minute; stale keys refresh and retry).
  ['refused-rotation', { meMode: 'seed', moves: [['otherRotate', 's1', 'alice', 'ok'], ['kick', 's1', 'carol'], ['refuse', 'rotate_too_soon'], ['lead', 's1', 'bob'], ['ready', 's1'], ['wait', 61000], ['state', 's1'], ['refuse', 'stale_keys'], ['otherRotate', 's1', 'alice', 'ok'], ['kick', 's1', 'alice'], ['ready', 's1'], ['tick']] }],
  // A first key for a new server.
  ['first-key', { meMode: 'seed', servers: [['s1', ['bob', 'alice']], ['s2', ['bob']]], moves: [['lead', 's1', 'bob'], ['state', 's2'], ['ready', 's2']] }],
  // L: DMs go post-quantum and never back (d3 vs d2), a d2 dated after that is flagged, a relabelled DM is refused.
  ['dm-pq', { meMode: 'seed', moves: [['dmWrite', 'alice', false], ['dmWrite', 'dave', false], ['dmOpen', 'carol', 'd3'], ['dmOpen', 'carol', 'd2late'], ['pqBreak', 'carol', 'badSig'], ['user', 'carol'], ['dmWrite', 'carol', false], ['dmWrite', 'carol', true], ['dmOpen', 'alice', 'd2']] }],
  ['dm-relabel', { meMode: 'seed', moves: [['dmWrite', 'carol', false], ['dmRelabel', 'd-carol', 'dave'], ['dmWrite', 'carol', false], ['dmOpen', 'carol', 'd2'], ['sdp', 'dave', 'dm:d-carol', 'ok'], ['sdp', 'alice', 'dm:d-alice', 'ok'], ['sdp', 'carol', 'dm:d-alice', 'ok']] }],
  ['dm-key-change', { meMode: 'seed', moves: [['dmOpen', 'alice', 'd2'], ['keyChange', 'alice', true], ['dmOpen', 'alice', 'old'], ['dmOpen', 'alice', 'd2'], ['dmWrite', 'alice', false], ['accept', 'alice'], ['dmWrite', 'alice', false]] }],
  ['dm-p256-only', { meMode: 'none', moves: [['dmWrite', 'alice', false], ['dmOpen', 'alice', 'd3'], ['dmWrite', 'dave', false]] }],
  ['dm-no-seed', { meMode: 'noSeed', moves: [['dmWrite', 'alice', false], ['dmWrite', 'dave', false], ['dmOpen', 'alice', 'd3']] }],
  // K: channel messages: verified, by a key from before a reset, forged, or at an epoch never handed out.
  ['messages', { meMode: 'seed', moves: [['otherRotate', 's1', 'alice', 'ok'], ['msg', 's1', 'alice', 'ok'], ['msg', 's1', 'carol', 'forged'], ['msg', 's1', 'carol', 'unknown'], ['keyChange', 'alice', true], ['msg', 's1', 'alice', 'old'], ['msg', 's1', 'alice', 'ok'], ['accept', 'alice'], ['msg', 's1', 'alice', 'ok']] }],
  // A-5: pushes of your own record never change your keys (a listed PQ key stays yours, a server-chosen identity key
  // is ignored) and leave the sticky marks they don't name as they were.
  ['self-push', { meMode: 'stale', moves: [['otherRotate', 's1', 'alice', 'w1'], ['selfPush', 'plain'], ['otherRotate', 's1', 'alice', 'ok'], ['selfPush', 'swap'], ['dmWrite', 'alice', false], ['kick', 's1', 'carol'], ['lead', 's1', 'bob'], ['ready', 's1'], ['selfPush', 'marks'], ['otherRotate', 's1', 'alice', 'w1']] }],
  // Group keys live for one session: after a restart they come again from the server and are checked again (F-6,
  // F-9, F-10): alice's unaccepted key change makes her an untrusted sharer of the very key held before.
  ['restart', { meMode: 'stale', moves: [['otherRotate', 's1', 'alice', 'w1'], ['ready', 's1'], ['restart'], ['state', 's1'], ['ready', 's1'], ['keyChange', 'alice', true], ['restart'], ['state', 's1'], ['ready', 's1'], ['msg', 's1', 'alice', 'ok']] }],
  // F-1: a keyEpoch of -1 below the epochs held: a rollback, never "no key yet".
  ['rollback-negative', { meMode: 'seed', moves: [['otherRotate', 's1', 'alice', 'ok'], ['otherRotate', 's1', 'carol', 'ok'], ['rollback', 's1', 'negative'], ['ready', 's1'], ['tick']] }],
  // K-3/K-7: plaintext posts: a webhook bot this device never loaded (and in a quoted reply), a member, the news bot.
  ['legacy', { meMode: 'seed', moves: [['legacy', 's1', 'hook', true, true, false], ['legacy', 's1', 'alice', true, true, false], ['legacy', 's1', 'alice', false, false, false], ['legacy', 's1', 'newsbot00000000000001', true, true, false], ['legacy', 's1', 'hook', false, true, false], ['restart'], ['legacy', 's1', 'hook', true, true, true]] }],
  // M: call handshakes.
  ['calls', { meMode: 'seed', moves: [['sdp', 'alice', 'dm', 'ok'], ['sdp', 'alice', 'voice', 'ok'], ['sdp', 'alice', 'text', 'ok'], ['sdp', 'alice', 'voice', 'forged'], ['sdp', 'bob', 'voice', 'ok'], ['sdp', 'carol', 'voice', 'none'], ['sdp', 'carol', 'voice', 'ok'], ['keyChange', 'carol', true], ['sdp', 'carol', 'voice', 'ok'], ['sdp', 'dave', 'nowhere', 'ok']] }],
];

// ---------------------------------------------------------------- run
const out = { e2eeSha256: createHash('sha256').update(fs.readFileSync(HEARTH + 'public/js/e2ee.js')).digest('hex'), secureSha256: createHash('sha256').update(fs.readFileSync(HEARTH + 'public/js/secure.js')).digest('hex'), people: Object.fromEntries(['bob'].map((n) => [n, { id: people[n].id, pkcs8: people[n].pkcs8, signPkcs8: people[n].signPkcs8, publicKey: people[n].publicKey, signPublicKey: people[n].signPublicKey, pqSeed: people[n].pqSeed }])), sequences: [] };
const t0 = process.hrtime.bigint();
if (args.includes('--targeted')) for (const [name, script] of T) out.sequences.push(await runSequence(name, 1, script));
const n = Number(opt('--random', 0));
const first = Number(opt('--from', 1));
for (let i = first; i < first + n; i++) out.sequences.push(await runSequence(`random-${i}`, i, {}));
const text = JSON.stringify(out) + '\n';
const events = out.sequences.reduce((a, s) => a + s.events.length, 0);
const reqs = out.sequences.reduce((a, s) => a + s.events.reduce((b, e) => b + e.obs.reqs.length, 0), 0);
const dt = Number(process.hrtime.bigint() - t0) / 1e9;
const target = opt('--out', null);
if (args.includes('--check')) {
  const was = fs.readFileSync(new URL('./out/keys-diff.json', import.meta.url), 'utf8');
  if (was !== text) { console.error('keys-diff: the targeted trace changed: secure.js decides differently now. Regenerate (npm run gen:keys-diff) and make the Rust key manager agree.'); process.exit(1); }
  console.log(`keys-diff: ${out.sequences.length} targeted sequences match`);
} else if (target) {
  fs.writeFileSync(target, text);
  console.log(`keys-diff: ${out.sequences.length} sequences, ${events} events, ${reqs} requests -> ${target} (${dt.toFixed(1)} s)`);
} else process.stdout.write(text);

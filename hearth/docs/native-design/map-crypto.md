# Cindrly client cryptography: implementation-grade spec for a native client

Source of truth: `hearth/public/js/e2ee.js` (1124 lines), `secure.js` (policy on top), `binding.js`, `attachments.js`,
server checks in `server/index.js` / `server/accounts.js`, push in `server/apns.js` + HearthKit. All paths below are
relative to `/home/user/Pandabear445.github.io/hearth`. A native client must produce bytes the web client accepts and
accept every byte string the web client produces. **No X25519 anywhere**: every classical DH is ECDH P-256; the
"hybrid" is P-256 ECDH + ML-KEM-768 (e2ee.js:14-20, 345-356).

---------------------------------------------------------------------------------------------------------------------

## 0. Conventions used everywhere

| Item | Exact rule | Cite |
|---|---|---|
| Text encoding | All labels/AAD/signed text are UTF-8 (`TextEncoder`) | e2ee.js:43 |
| `b64` | **Standard** base64 (`+/`) **with** `=` padding | e2ee.js:50-55 |
| `unb64` | `atob`: lenient (accepts missing padding/whitespace). Native decoder should be lenient on input, strict on output | e2ee.js:56-61 |
| base64url | only for binding `u` (no padding, 22 chars) and push keys | binding.js:37-42 |
| `toHex` | lowercase hex | e2ee.js:62 |
| `sealBytes(key, bytes, aad?)` | `b64(iv12) + ':' + b64(AES-256-GCM(ct‖tag16))`; iv = 12 random bytes; AAD UTF-8 if given, else **no AAD** | e2ee.js:153-160, 89 |
| AES-GCM | 256-bit key, 96-bit IV, 128-bit tag appended to ciphertext (WebCrypto layout `ct‖tag`) | e2ee.js:89-91 |
| `hkdfAes(ikm, salt, info)` | HKDF-SHA256, L = 32 bytes, used directly as AES-256-GCM key | e2ee.js:85-88 |
| ECDH output | WebCrypto `deriveBits(256)` = raw 32-byte **x-coordinate**, no hashing | e2ee.js:357 |
| Public key encoding | SPKI DER, uncompressed point, **91 bytes**, b64 → 124 chars; canonical form required: regex `^[A-Za-z0-9+/]{122}==$`, prefix hex `3059301306072a8648ce3d020106082a8648ce3d03010703420004`, re-encode equals input | e2ee.js:71-83 |
| Private key storage | PKCS#8 DER (WebCrypto export; includes the public key in ECPrivateKey `[1]`). Same encoding for ECDH and ECDSA keys (OID id-ecPublicKey + prime256v1) | e2ee.js:180, 211, 401 |
| ECDSA | P-256, SHA-256, signature is **IEEE-P1363 raw r‖s (64 bytes)**, b64. Not DER. Server verifies with `dsaEncoding: 'ieee-p1363'`. Verifiers must accept high-S (WebCrypto does not normalize) | e2ee.js:47, 417-423; server/index.js:2688, 2718 |
| Signed text | `sign(key, text)` signs UTF-8 of `text` | e2ee.js:417 |
| `padded(payload)` | `bytes = UTF8(JSON.stringify(payload))`, `n = len`, `step = n < 4096 ? 256 : 1024`, output length `ceil((n+1)/step)*step`, filled with 0x20 after the JSON (always ≥1 space) | e2ee.js:96-103 |
| Decrypted payload | `JSON.parse` of the whole plaintext (trailing spaces OK) | e2ee.js:469 |
| Framing `framed(parts)` | for each part: 4-byte big-endian length ‖ bytes | e2ee.js:351 |
| Epoch in text | decimal, no leading zeros (`${epoch}`); readers use the **string as written** in the ciphertext for AAD/HKDF/sig | e2ee.js:630-649 |

---------------------------------------------------------------------------------------------------------------------

## 1. Account key derivation (password → authKey, wrapKey)

`GET /api/auth/params?username=` → `{kdf:'argon2id', salt}` or `{kdf:'pbkdf2'}`; unknown usernames get a stable fake
salt (HMAC of username) (server/index.js:2259-2267). Salt validation `^[A-Za-z0-9+/=]{20,64}$` (server/index.js:2253).
New salt: `b64(16 random bytes)` (e2ee.js:121). Usernames `^[a-zA-Z0-9_.]{2,24}$` (server/index.js:2253) so
`toLowerCase` is ASCII-only.

### 1a. Argon2id (current) — e2ee.js:120-140
- `master = Argon2id(password = UTF8(NFKC(password)), salt = unb64(salt) [16 bytes], t = 3, m = 65536 KiB (64 MiB), p = 1, len = 32)`
  (e2ee.js:120, 128-134). hash-wasm `argon2id` → version 0x13, no secret, no associated data (hash-wasm ^4.12.0,
  package.json:24; served from server/index.js:1673).
- `authBits = HKDF-SHA256(ikm=master, salt=32×0x00, info="hearth-auth-v2", L=32)`; `authKey = lowercase hex(authBits)` (64 chars) (e2ee.js:136, 139).
- `wrapKey = HKDF-SHA256(ikm=master, salt=32×0x00, info="hearth-wrap-v2", L=32)` → AES-256-GCM key, never sent (e2ee.js:137).
- Server: `authKey` must match `^[0-9a-f]{64}$`, bcrypt(cost 11)-hashed (server/accounts.js:426, 434; compare :150).

### 1b. PBKDF2 legacy — e2ee.js:142-151
- `u = username.toLowerCase()`; password **not** normalized (raw UTF-8).
- `authBits = PBKDF2-HMAC-SHA256(pw, salt=UTF8("hearth-auth:"+u), 310000, 32)`; `authKey = hex`.
- `wrapKey = PBKDF2-HMAC-SHA256(pw, salt=UTF8("hearth-wrap:"+u), 310000, 32)` used **directly** as AES key.
- Upgrade on login: new Argon2id salt, `rewrapPrivateKey(old, new, encPrivateKey)` (app.js:511-513).

### 1c. Auxiliary proofs (HMAC over ECDH with a one-off server P-256 key, SPKI b64)
- Reset proof: `HMAC-SHA256(key = ECDH(myIdPriv, serverPub).x, "hearth-reset-proof|${userId}|${nonce}")` → b64 (e2ee.js:259-263; server/accounts.js:395).
- Signing-key upload proof: `HMAC-SHA256(ECDH(...), "hearth-sign-key-proof|${userId}|${nonce}|${signPublicKey}")` (e2ee.js:278-282; server/index.js:2686) plus an ECDSA signature by the new signing key over `"hearth-sign-key|${userId}|${identityPub}|${nonce}"` (secure.js:306-307; server/index.js:2688).
- Own-key self check (local only): `ownsPublicKey` (ECDH both ways with a throwaway key, e2ee.js:267-275); sign/verify `"hearth-own-key|${id}|${b64(16 rand)}"` (secure.js:225).
- `envelopeHash(encPrivateKey) = hex(SHA-256(UTF8(encPrivateKey string)))`, sent as `fromEnvelope` (e2ee.js:330).

---------------------------------------------------------------------------------------------------------------------

## 2. Identity key envelope (`encPrivateKey`) — e2ee.js:187-255

- Identity key: ECDH P-256. `publicKey` = canonical SPKI b64 (§0).
- Plaintext ("envelope bytes"), two forms:
  - **Legacy**: raw PKCS#8 (first byte 0x30).
  - **v1 (since 1.40)**: `0x48 0x51 0x01` ('H','Q',1) ‖ `len(pkcs8)` u16 big-endian ‖ PKCS#8 ‖ **64-byte ML-KEM seed** (e2ee.js:194-198). Parse: first byte ≠ 0x48 ⇒ legacy; else bytes[1..2] must be 0x51,0x01 and total length must equal `5 + n + 64` (e2ee.js:200-206).
- `encPrivateKey = sealBytes(wrapKey, envelopeBytes)` — **no AAD** (e2ee.js:214, 221).
- `rewrapPrivateKey(old, new, s)`: open with old, seal the same bytes with new, no AAD (e2ee.js:386-389). Used for password change, PBKDF2 upgrade, recovery copy. Bytes are opaque (PQ seed carried).
- `addPqToEnvelope`: open, if legacy (or `replace`) repack with given/new seed, reseal (e2ee.js:245-255).
- `pickResetSeed` rules for which seed survives a recovery reset (e2ee.js:234-240).
- Server size bound: `isB64ish(encPrivateKey, 4000)` (server/accounts.js:426).

---------------------------------------------------------------------------------------------------------------------

## 3. Post-quantum key (ML-KEM-768, FIPS 203) — e2ee.js:283-343

| Constant | Value | Cite |
|---|---|---|
| seed | 64 bytes = `d (32) ‖ z (32)` (noble `keygen(seed)`: `KPKE.keygen(seed[0:32])`, `z = seed[32:64]`) | e2ee.js:289; public/vendor/ml-kem.js (noble 0.7.1) |
| public key (ek) | 1184 bytes, b64 length 1580 | e2ee.js:290, 318 |
| ciphertext | 1088 bytes | e2ee.js:291 |
| secret key | FIPS 203 expanded dk (2400 bytes): `dk_pke ‖ ek ‖ H(ek) ‖ z` | ml-kem.js keygen |
| shared secret | 32 bytes | — |

- Keygen is deterministic from the seed (`ML-KEM.KeyGen_internal(d, z)`) (e2ee.js:294-304). The seed lives only in the password envelope (§2) and in device storage (IndexedDB `${userId}|pq`, e2ee.js:1121-1122).
- Encapsulation-key check (FIPS 203 §7.2 modulus check) done manually: for i in 0..1152 step 3, `b0 | (b1&0x0f)<<8 < 3329` and `(b1>>4) | b2<<4 < 3329` (e2ee.js:310-316). Native must replicate (some libs don't check).
- Published signature: `ECDSA(signKey, "hearth-pq-key-v1|${userId}|${identityPub}|${pqPublicKeyB64}")` (e2ee.js:336-343; server/db.js:1797; server/index.js:2718).
- Fingerprint (server lists as `user.pq`): `b64(SHA-256(ek)[0:16])` (e2ee.js:332-335; server/index.js:217-225).
- Fetch: `GET /users/:id/pq-key` → `{publicKey, pqPublicKey, pqSig}`; batch `POST /users/pq-keys {ids}` (secure.js:547, 564). Accepted only if `r.publicKey === user.publicKey`, fingerprint matches `user.pq`, and signature verifies with the user's current signing key(s) (secure.js:569-575).

### 3a. Hybrid combiner `hybridKey` — e2ee.js:345-356
```
salt = SHA-256( UTF8(label + "|" + ctx + "|") ‖ framed(transcript) )
ikm  = kemSharedSecret ‖ dh_1 ‖ dh_2 ...      (raw 32-byte ECDH x-coords)
key  = HKDF-SHA256(ikm, salt, info = UTF8(label + "|" + ctx), L=32)  → AES-256-GCM
```

---------------------------------------------------------------------------------------------------------------------

## 4. Signing key (ECDSA P-256) — e2ee.js:391-429

- `selfKey = HKDF(ikm = ECDH(idPriv, idPub).x, salt = 32×0x00, info="hearth-self-wrap-v1")` (e2ee.js:394-397).
- `encSignPrivateKey = sealBytes(selfKey, PKCS#8(signPriv), aad="hearth-sign-key")` (e2ee.js:402, 408).
- `signPublicKey` = canonical SPKI b64 (same 91-byte header).
- `verifyAny(list, text, sig)` returns the first key in the list that verifies (e2ee.js:426-429); trust classes (`now`, `pinned`, `listed`) come from secure.js `keysOf` (secure.js:184-201).

---------------------------------------------------------------------------------------------------------------------

## 5. Direct messages

Message payload JSON (all formats): `t` text, `f` files (§8), `p` poll `{q,o[2..10],m}`, `x` disappear secs, `l` link
previews, binding `u,r,th,ts,v,sch` (§7), `ph {i,u}` (secure.js:20-25, 974, 1225; binding.js:7-14, 76-82;
disappear.js:36).

### 5a. d2 (P-256 only; current fallback) — e2ee.js:431-470
```
base = ECDH(myIdPriv, theirIdPub).x
salt = 32 random; iv = 12 random
key  = HKDF(base, salt, info="hearth-dm-v2|"+dmId)
ct   = AES-GCM(key, iv, padded(payload), aad="hearth-d2|"+dmId+"|"+authorId)
text = "d2:" b64(salt) ":" b64(iv) ":" b64(ct)
```
Not signed (deniable). Readers try every candidate identity key of the peer (`dmKeys`, secure.js:1198-1204).

### 5b. v1 (read-only legacy)
`key = HKDF(base, salt=UTF8("hearth-dm-salt"), info="hearth-dm-v1")`, text `v1:<iv>:<ct>` via sealBytes, no AAD (e2ee.js:447-451, 462-465). Legacy DM files: `iv12 ‖ ct` under this key, no AAD (e2ee.js:472-475).

### 5c. d3 (hybrid PQ; used once both sides have verified PQ keys) — e2ee.js:477-545
```
raw   = 32 random
iv    = 12 random
mkey  = HKDF(raw, salt=UTF8("hearth-d3-msg"), info="hearth-d3-msg|"+dmId+"|"+authorId)
ct    = AES-GCM(mkey, iv, padded(payload), aad="hearth-d3|"+dmId+"|"+authorId)
h     = b64(SHA-256(iv ‖ ct))
eph   = fresh P-256 key pair (shared by both wraps)
for R in [peer, author]:
  ctx_R = "hearth-d3|"+dmId+"|"+authorId+"|"+R.id+"|"+h
  (kemCt_R, ss) = ML-KEM-768.Encaps(R.pqPub)
  dhs   = [ECDH(eph, R.idPub), ECDH(authorIdPriv, R.idPub)]
  wkey  = hybridKey(label="hearth-d3", ctx=ctx_R, ss, dhs,
                    transcript=[ephSPKI, kemCt_R, R.idPubSPKI, authorIdPubSPKI, R.pqPub(1184)])
  wiv   = 12 random
  wrap_R = wiv ‖ AES-GCM(wkey, wiv, raw, aad=ctx_R)       // 12+32+16 = 60 bytes (e2ee.js:490)
text = "d3:" ephSPKI ":" kemCt_peer ":" wrap_peer ":" kemCt_author ":" wrap_author ":" b64(iv) ":" b64(ct)
```
Reader (e2ee.js:516-545): exactly 8 fields; kem fields must decode to 1088 bytes, wraps to 60, iv to 12; if
`authorId === myId` use the author pair else the peer pair; `ctx` uses `myId` as recipient; transcript
`[eph, kct, myPub, candidateAuthorPub, myPqPub]`; try each candidate author identity key (index returned).
Policy (secure.js:1124-1166): d3 iff peer PQ key verified AND (own seed present); once a DM is seen PQ
(`hearth.dmpq.<me>` store, e2ee.js:981-1005) never write d2 again; a d2 from peer dated `ts > firstPQ + 10 min`
is flagged `noPq` (secure.js:1186-1192).

---------------------------------------------------------------------------------------------------------------------

## 6. Server / group-chat keys (one 32-byte key per server "epoch")

Group chats are servers internally (same `serverId` keying; secure.js:1251, 1312).

### 6a. keyCheck — e2ee.js:550-553
`check = b64( SHA-256( UTF8("hearth-key-check|"+serverId+"|"+epoch+"|") ‖ raw )[0:18] )` (24 chars). Readers
reject a key whose check differs (secure.js:671).

### 6b. w1 wrap (P-256 ECIES, signed) — e2ee.js:555-573, 591-600
```
eph  = fresh P-256; ephPub = SPKI b64
ctx  = "hearth-gk|"+serverId+"|"+epoch+"|"+recipientId+"|"+wrapperId
key  = HKDF(ECDH(eph, recipientIdPub).x, salt = SPKI(ephPub)[-32:]  (i.e. the point's Y coordinate), info = ctx)
ct   = AES-GCM(key, iv12, raw, aad = ctx)
body = ephPub ":" b64(iv) ":" b64(ct)
sig  = ECDSA(wrapperSignKey, ctx + "|" + body)
w    = "w1:" body ":" sig
```
### 6c. w2 wrap (hybrid, `wrapGroupKey2`) — e2ee.js:574-585, 601-615
```
ctx  = "hearth-gk2|"+serverId+"|"+epoch+"|"+recipientId+"|"+wrapperId
(kemCt, ss) = Encaps(recipientPq)
key  = hybridKey("hearth-gk2", ctx, ss, dhs=[ECDH(eph, recipientIdPub)],
                 transcript=[ephSPKI, kemCt, recipientIdPubSPKI, recipientPq(1184)])
body = ephPub ":" b64(kemCt) ":" b64(iv) ":" b64(AES-GCM(key, iv, raw, aad=ctx))
w    = "w2:" body ":" ECDSA(signKey, ctx + "|" + body)
```
Reader verifies signature **before** decapsulating; plaintext must be 32 bytes. w2 is used whenever the recipient has
a verified PQ key (e2ee.js:562). Server shape check: w1 5 fields, eph 60-120 B, iv 12, ct 48, sig 64-72 B; w2 6 fields,
kem 1088, total ≤ 2000 chars (server/index.js:3448-3466).

### 6d. Epoch protocol (secure.js)
- `GET /servers/:id/keys` state (server/index.js:3507); `POST .../keys/rotate {epoch: keyEpoch+1, check, wraps{uid:w}, pubs{uid:idPub}, pqs{uid:fp|null}, deferred[]}` (secure.js:862-877; server/index.js:3572); `POST .../keys/share {epoch, wraps, pubs, pqs}` (secure.js:879-889; server :3619); `POST .../keys/bad {epoch}` (secure.js:688; server :3653).
- Acceptance rules (secure.js:630-686): reject `k.epoch > st.keyEpoch`; current key must be wrapped by a current member with a `now`-trusted signing key; own copy only if own keys proven; history keys may verify with `pinned` or (read-only) `listed` keys; keys received from others are re-wrapped to self (`keepForMyself`); rollback detection if server's current epoch < held max (secure.js:597-600, 923-927).
- Lead-wait 3000 ms, share-wait 1000 ms, wrap concurrency 8 (secure.js:122-123, 846).

### 6e. c2 channel/group message — e2ee.js:626-651
```
salt 32, iv 12 random
aad  = "hearth-c2|"+channelId+"|"+epoch+"|"+authorId
key  = HKDF(ikm=raw, salt, info="hearth-msg-v2|"+channelId)      // serverId NOT in derivation
ct   = AES-GCM(key, iv, padded(payload), aad)
body = epoch ":" b64(salt) ":" b64(iv) ":" b64(ct)
text = "c2:" body ":" ECDSA(signKey, aad + "|" + body)
```
Decrypt first, then verify; unverified ⇒ shown as unverified, not dropped (e2ee.js:643-651; secure.js:971-976).
Ciphertext cap 64000 chars (server/index.js:4143).

### 6f. Satellite formats sharing these keys (must also be supported)
| Format | Key / info | AAD | Signed | Cite |
|---|---|---|---|---|
| `tc1:<epoch>:<salt>:<iv>:<ct>:<sig>` photo tag | HKDF(raw, salt, "hearth-tag-v1\|"+channelId) | `hearth-tc1\|ch\|epoch\|msgId\|fileIndex\|tagId\|author` | sig over `aad\|body` | e2ee.js:661-693 |
| `td1:<salt>:<iv>:<ct>` DM tag | HKDF(dmBase, salt, "hearth-dm-tag-v1\|"+dmId) | `hearth-td1\|dm\|msgId\|fileIndex\|tagId\|author` | no | e2ee.js:694-707 |
| tag plaintext | `padded({n, fu})` must be exactly 256 B | | | e2ee.js:663-667 |
| `lkc1:<epoch>:<salt>:<iv>:<ct>:<sig>` group background | HKDF(raw, salt, "hearth-look-v1\|"+serverId) | `hearth-lkc1\|serverId\|epoch\|version\|author` | yes | e2ee.js:718-762 |
| `lkd1:<salt>:<iv>:<ct>` DM background | HKDF(dmBase, salt, "hearth-dm-look-v1\|"+dmId) | `hearth-lkd1\|dm\|version\|author` | no | e2ee.js:763-778 |
| look plaintext | JSON padded with spaces to exactly 512 B (not `padded`) | | | e2ee.js:720-736 |
| `x1:<iv>:<ct>` personal vault | `vaultKey = HKDF(ECDH(idPriv,idPub).x, salt=UTF8("hearth-vault-salt"), info="hearth-vault-v1")` | `hearth-vault\|kind\|id` | no | e2ee.js:371-385 |
| vault kinds | `saved`, `scheduled` (drafts), `myreels`, `nicknames`, `wordfilter`, `sound`, `sound-layout`, Recall kinds | | | app.js:5010, 9892; my-reels.js:52; personal-names.js:85; wordfilter-app.js:71; soundboard.js:44-61; recall-host.js:62 |
| Voice SDP | — | — | ECDSA over `hearth-voice\|channelId\|from\|to\|type\|sdp`, verified against **pinned** signing key | secure.js:1372-1435 |

No media-frame E2EE exists (calls are DTLS-SRTP with signed SDP only).

---------------------------------------------------------------------------------------------------------------------

## 7. Message binding (binding.js) — inside the encrypted payload, not crypto itself

- `u`: 16 random bytes base64url no padding (22 chars, `^[A-Za-z0-9_-]{22}$`), stable across edits (binding.js:32, 37-42).
- `r`, `th`: server ids `^[A-Za-z0-9_-]{1,64}$` or null (binding.js:33, 43).
- `ts`: ms, sender clock corrected by server offset; `v`: edit count 0..1,000,000; `sch: 1` for scheduled (binding.js:34, 47-62).
- Check vs server: reply/thread mismatch, `|createdAt − ts| > 10 min` (late allowance 24 h if `sch`), duplicate `u` under several ids, older `v` than seen (binding.js:28-31, 101-116).
- Only checked for trusted decrypts: DM opened with `now`/`pinned` key or channel message verified (binding.js:262-267).
- Persistent "highest version" store (max 2000, evict from heaviest author) and copy tracking (binding.js:156-228) must be ported to native storage.

---------------------------------------------------------------------------------------------------------------------

## 8. Attachments — e2ee.js:780-792

- Per file: `k = 32 random`, `blob = iv12 ‖ AES-256-GCM(k, iv, fileBytes)` (no AAD, whole file in one GCM op), `k` b64 (44 chars, `^[A-Za-z0-9+/]{43}=$`) goes into the message payload.
- File entry in `f[]`: `{url:"/uploads/<id>[.ext]", name≤255, type≤100, size, k, w?, h?, th?:{url,k}, alt?, sp?:1}` (app.js:9774; attachments.js:6, 18-32). Thumbnails are separately encrypted files with their own `k`.
- Upload is chunked; the client sends SHA-256 of the ciphertext at the end (files.js:4, 62, 87-107).
- Same scheme for chat-background images and soundboard sounds (chat-look.js:388; soundboard.js:93).
- Single-shot GCM means whole-file-in-memory; native can stream-decrypt only if it buffers the tag (AES-GCM streaming APIs exist in BouncyCastle/RustCrypto `aes-gcm` with `AeadInPlace`; GCM max 64 GiB).

---------------------------------------------------------------------------------------------------------------------

## 9. Recovery key — e2ee.js:162-177

- Code: 20 random bytes → RFC 4648 base32 (`A-Z2-7`) = 32 chars, joined in groups of 4 with `-` (e2ee.js:165-171).
- Normalize: uppercase, `0→O`, `1→I`, drop anything not `[A-Z2-7]`, must be 32 chars (e2ee.js:172-175).
- `recWrapKey = HKDF(ikm=UTF8("hearth-recovery|"+normalized), salt=unb64(recoverySalt) [16 B], info="hearth-recovery-v1")` (e2ee.js:176).
- `encPrivateKeyRecovery = rewrapPrivateKey(wrapKey, recWrapKey, encPrivateKey)` — same envelope bytes incl. PQ seed, no AAD; `PUT /me/recovery {authKey, encPrivateKeyRecovery, recoverySalt, fromEnvelope}` (settings.js:956-958). Reset flow: app.js:610-632.

---------------------------------------------------------------------------------------------------------------------

## 10. Safety numbers & fingerprints — e2ee.js:794-811

- `ka = publicKey+"|"+(signPublicKey||"")` per person; sort the two strings (JS UTF-16 code-unit order; all base64 ASCII so byte order equals); `d = SHA-512(UTF8("hearth-safety-v2|"+x+"||"+y))`; 12 groups: `((d[3i]<<16)|(d[3i+1]<<8)|d[3i+2]) % 100000`, zero-padded to 5 digits.
- `keyFingerprint = hex(SHA-256(UTF8(publicKey+"|"+(signPublicKey||""))))[0:40]` in groups of 4 separated by spaces.

---------------------------------------------------------------------------------------------------------------------

## 11. Pinning (TOFU) and PQ downgrade rules — e2ee.js:813-1085 (local state, must be reimplemented)

- Store per account `hearth.pins.<myId>`: `{ [userId]: {e, s, verified?, q?, old?: [{e,s,until,clock?}] (≤10)} }` (e2ee.js:819, 1045-1051).
- `judgePin` (e2ee.js:877-889): no pin ⇒ pin if canonical e; pinned & record lacks e ⇒ `changed` unless deleted-with-no-keys or record carries no key fields; e differs ⇒ changed; pinned s differs/missing-while-field-present ⇒ changed; pin had no s and one appears ⇒ `fill` unless `verified`.
- Change-seen timestamps `hearth.pinseen.<me>`; `PIN_SKEW = 10 min` (e2ee.js:902-921). `acceptPin` moves the prior key into `old` with `until = min(localSeen, serverRetiredAt)` (e2ee.js:1033-1054). `pinnedKeys(at)` returns old keys only for dated content `at <= until (+skew if clock)` (e2ee.js:1078-1085). Server-listed `pastKeys` (≤10, valid `retiredAt`) are usable only as `listed` for history (e2ee.js:847-857).
- PQ pins: `q` = PQ fingerprint noted at first sight if listed (`listPq`, regex `^[A-Za-z0-9+/=_-]{8,128}$`) or after verification (`pinPq`); once `q` is pinned and the server stops listing `user.pq` ⇒ refuse to encrypt to them (`pqKeyOf` throws) (e2ee.js:941-971; secure.js:556-560). Accepting a new identity key resets `q`; same identity keeps it (e2ee.js:1048-1050).
- Own PQ pin `hearth.pqself.<me>`: never write P-256-only for yourself once seen (e2ee.js:972-980).
- Deferred-share record `hearth.deferred.<me>` (≤200 entries) (e2ee.js:1060-1072).
- These live in `localStorage`; a native app starts with empty pins (first-use re-pin) unless a migration path is built. Document this to users.

---------------------------------------------------------------------------------------------------------------------

## 12. Push payloads

- Subscription keys: device P-256 key pair + 16-byte auth secret, sent as `p256dh` (65-byte uncompressed point, base64url) and `auth` (base64url) (HearthKit DeviceKeys.swift:1-35; android-push.js).
- Encryption: RFC 8291 + RFC 8188 `aes128gcm` via `web-push` (server/index.js:1990; server/apns.js:204). Decrypt (WebPushDecrypt.swift:8-80):
  `ecdh = ECDH(devPriv, keyid)`; `IKM = HKDF(salt=auth, ecdh, "WebPush: info\0"‖devPub65‖keyid65, 32)`;
  `CEK = HKDF(salt, IKM, "Content-Encoding: aes128gcm\0", 16)`; `nonce = HKDF(salt, IKM, "Content-Encoding: nonce\0", 12) XOR seq`;
  header `salt16‖rs u32BE‖idlen=65‖keyid`; record delimiter 0x02 last / 0x01 otherwise, then zero padding.
- Plaintext: JSON `{title, body, tag, url, at, generic, _: spaces}` padded so total is a multiple of 256, capped 3072 (2048 for APNs) (server/index.js:2056-2076). Title ≤200, body ≤300, generic ≤100 code points.
- APNs body: `{aps:{alert{title,body generic}, sound, mutable-content:1, interruption-level, thread-id}, v:1, tag, url, at, enc: base64(aes128gcm)}` (server/apns.js:194-212). No message content is ever in a push (server only knows who/where).
- Native Android without UnifiedPush would need FCM; the server only speaks Web Push (VAPID) + APNs today (server/index.js:1853-1862, 2113).

---------------------------------------------------------------------------------------------------------------------

## 13. Existing test vectors vs. needed

**Existing**
| Asset | Covers | Kind |
|---|---|---|
| `test/fixtures/apns-enc-vector.json` | APNs `enc` decrypt (RFC 8291) with fixed device key/auth | true KAT |
| `mobile/ios-native/HearthKit/Tests/HearthKitTests/Resources/node-vector.json` (+ `scripts/node-vector.js`) | RFC 8291 single record and 100-byte multi-record | true KAT |
| `test/pq-crypto.test.js:55-76` | vendored ML-KEM == noble 0.7.1, SHA-256 pin `1abe7fb6…40c6`; deterministic encaps equality | cross-impl, random inputs |
| `test/pq-crypto.test.js`, `test/crypto.test.js`, `test/crypto-hardening.test.js`, `test/message-binding.test.js`, `test/keys-*.test.js`, `test/recovery*.test.js`, `public/js/selftest.js` | round-trip/tamper/negative tests running the real e2ee.js in Node (`globalThis.window` shim + hash-wasm) | **no fixed bytes** |

**Needed (none of e2ee.js has a known-answer vector today)**: write `scripts/crypto-vectors.mjs` that imports the real
`public/js/e2ee.js` in Node with a seeded `crypto.getRandomValues` (also drives noble's ML-KEM encaps randomness) and
fixed imported PKCS#8 keys (WebCrypto `generateKey` cannot be seeded, so vectors use fixed identity/signing keys and
for ephemeral keys capture what was generated), emitting JSON for:
1. Argon2id deriveKeys (3 cases incl. non-ASCII NFKC password) and PBKDF2 legacy (2 cases).
2. Envelope seal/open: legacy and HQ01 forms; recovery code normalization + recoveryWrapKey; rewrap.
3. selfKey/encSignPrivateKey; vaultKey + x1 for 2 kinds.
4. ML-KEM keygen from seed (pub, sk, fp); modulus-check negatives; encaps with fixed m.
5. d2, v1, d3 (own-message and peer-message decrypt, multiple candidate author keys).
6. keyCheck, w1, w2 (with signature), c2 (incl. a ≥4096-byte payload for 1024-step padding).
7. tc1/td1/lkc1/lkd1.
8. safetyNumber/keyFingerprint; canonicalKey positive/negative; pqFingerprint.
9. HMAC proofs (reset, sign-key-proof) with fixed server key.
10. Attachment encrypt/decrypt.
11. binding.js `checkBinding` table cases (pure logic, JSON in/out).
Plus a **reverse harness**: CI runs native code to encrypt, then Node decrypts with real e2ee.js (ECDSA signatures and
ephemeral DH are random, so "web decrypts native output" is the only real interop proof). ECDSA vectors are verify-only.

---------------------------------------------------------------------------------------------------------------------

## 14. Library mapping (exact-match notes)

| Primitive | Rust (recommended single core, FFI to all 4 platforms) | Swift (Apple) | Kotlin (Android/JVM) | Dart (Flutter) |
|---|---|---|---|---|
| Argon2id 0x13 t3 m64MiB p1 L32 | `argon2` (`Argon2::new(Algorithm::Argon2id, Version::V0x13, Params::new(65536,3,1,Some(32)))`) | none in CryptoKit → libsodium `crypto_pwhash` (ALG_ARGON2ID13, opslimit 3, memlimit 67108864; p fixed at 1 = match) via swift-sodium, or Rust | BouncyCastle `Argon2BytesGenerator` (ARGON2_id, VERSION_13) or lazysodium-android | `cryptography` Argon2id (pure Dart, slow at 64 MiB) / pointycastle `Argon2BytesGenerator`; prefer Rust |
| NFKC | `unicode-normalization` | `precomposedStringWithCompatibilityMapping` | `java.text.Normalizer.Form.NFKC` | `unorm_dart` |
| PBKDF2-SHA256 310k | `pbkdf2` + `hmac` + `sha2` | CommonCrypto `CCKeyDerivationPBKDF` | `PBKDF2WithHmacSHA256` (JCA) | `cryptography` Pbkdf2 |
| HKDF-SHA256 | `hkdf` | `HKDF<SHA256>` | BC `HKDFBytesGenerator` (or 20-line HMAC) | `cryptography` Hkdf |
| AES-256-GCM (ct‖tag) | `aes-gcm` | `AES.GCM` (`combined` minus nonce = ct‖tag) | `AES/GCM/NoPadding`, 128-bit tag (same layout) | `cryptography` AesGcm (tag separate: concat) |
| P-256 ECDH (x-coord) | `p256` (`ecdh` feature; `diffie_hellman().raw_secret_bytes()`) | `P256.KeyAgreement` (`sharedSecretFromKeyAgreement`, then `withUnsafeBytes` — raw x) | JCA `KeyAgreement("ECDH")` | `cryptography`/`pointycastle` ECDH |
| SPKI/PKCS#8 | `p256` + `pkcs8`/`spki` features (`to_public_key_der`, `from_pkcs8_der`) | `derRepresentation` (SPKI / PKCS#8) — verify cross-import with WebCrypto in vectors | `X509EncodedKeySpec` / `PKCS8EncodedKeySpec` | `pointycastle` ASN.1 / `basic_utils` |
| ECDSA P-256 SHA-256, P1363 64 B | `p256::ecdsa` (`Signature::to_bytes()` is r‖s); verify accepts high-S | `P256.Signing` `rawRepresentation` | JCA emits **DER** → convert to r‖s (BC has `SHA256withPLAIN-ECDSA`) | `pointycastle` ECDSA (manual r‖s) |
| ML-KEM-768 seed d‖z | `ml-kem` 0.2: `MlKem768::generate_deterministic(&d,&z)`; 0.3: `DecapsulationKey::from_seed(d‖z)`; encaps deterministic behind `deterministic` feature for KATs. Do the FIPS 203 modulus check manually | CryptoKit `MLKEM768.PrivateKey(seedRepresentation:)` — **iOS 26 / macOS 26 only**; otherwise Rust | BouncyCastle ≥1.79 `MLKEMKeyPairGenerator` / `MLKEMPrivateKeyParameters(ml_kem_768, seed64)` | no mature pure-Dart ML-KEM → Rust via flutter_rust_bridge |
| SHA-256/512, HMAC | `sha2`, `hmac` | CryptoKit | JCA | `crypto` / `cryptography` |
| base32 (recovery) | `data-encoding` BASE32_NOPAD | hand-roll 10 lines | hand-roll / Apache codec | hand-roll |
| RFC 8291 push | `ece` (Mozilla) or ~80 LOC by hand | existing `WebPushDecrypt.swift` | port of WebPushDecrypt (~80 LOC) | Rust |
| CSPRNG | `getrandom`/`rand_core::OsRng` | `SecRandomCopyBytes` | `SecureRandom` | `Random.secure()` |
| Zeroize | `zeroize` | — | — | — |

Recommendation: one Rust crate (`cindrly-crypto`) implementing §1-§12 bit-exact, exposed via UniFFI (Swift/Kotlin) or
flutter_rust_bridge (Dart), with the Node vector generator as the oracle in CI. This avoids four divergent ports and the
iOS-26-only CryptoKit ML-KEM.

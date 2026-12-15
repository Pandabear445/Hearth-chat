//! The signing key and signatures, as e2ee.js has them (map-crypto.md sections 0 and 4).
//!
//! - ECDSA P-256 with SHA-256 over the UTF-8 of a text. A signature is the IEEE P1363 form WebCrypto makes: r || s,
//!   64 bytes, in base64. DER is refused; a high S is accepted (WebCrypto does not normalise it).
//! - The private half is sealed for every device of the account with the "self key", HKDF over ECDH(identity key,
//!   own public identity key): `encSignPrivateKey = sealBytes(selfKey, PKCS#8, aad "hearth-sign-key")`.
//! - The ML-KEM public key is published signed: "hearth-pq-key-v1|userId|identityPub|pqPub".

use crate::identity::{ecdh, hkdf32, os_fill, parse_public_key, pkcs8_der, public_key_b64, secret_from_pkcs8};
use crate::{b64, dm, keys, unb64, Error};
use p256::{
    ecdsa::{
        signature::{Signer, Verifier},
        Signature, SigningKey, VerifyingKey,
    },
    pkcs8::DecodePublicKey,
    SecretKey,
};
use zeroize::Zeroizing;

/// The associated data of a sealed signing key.
const SIGN_KEY_AAD: &str = "hearth-sign-key";

/// e2ee.js selfKey(): HKDF(ECDH(identity key, `id_pub_b64`), 32 zero bytes, "hearth-self-wrap-v1"). Only someone with
/// the identity key can work it out. `id_pub_b64` is the account's published identity key, as e2ee.js uses it.
pub fn self_key(id_secret: &SecretKey, id_pub_b64: &str) -> Result<Zeroizing<[u8; 32]>, Error> {
    let bits = ecdh(id_secret, &parse_public_key(id_pub_b64)?);
    Ok(hkdf32(bits.as_ref(), &[0u8; 32], b"hearth-self-wrap-v1"))
}

/// A new signing key (e2ee.js createSigningKey): the key, its published public half and its sealed private half.
pub struct NewSigningKey {
    pub signing_key: SigningKey,
    pub sign_public_key: String,
    pub enc_sign_private_key: String,
}

impl std::fmt::Debug for NewSigningKey {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("NewSigningKey").field("sign_public_key", &self.sign_public_key).finish_non_exhaustive()
    }
}

/// e2ee.js createSigningKey(myPriv, myPub).
pub fn create_signing_key(id_secret: &SecretKey, id_pub_b64: &str) -> Result<NewSigningKey, Error> {
    let secret = SecretKey::random(&mut rand_core::OsRng);
    seal_signing_key_rng(id_secret, id_pub_b64, secret, &mut os_fill)
}

fn seal_signing_key_rng(
    id_secret: &SecretKey,
    id_pub_b64: &str,
    secret: SecretKey,
    rng: &mut dyn FnMut(&mut [u8]),
) -> Result<NewSigningKey, Error> {
    let key = self_key(id_secret, id_pub_b64)?;
    let mut iv = [0u8; 12];
    rng(&mut iv);
    let enc_sign_private_key = keys::seal_inner(&key, &iv, &pkcs8_der(&secret), SIGN_KEY_AAD.as_bytes());
    Ok(NewSigningKey {
        sign_public_key: public_key_b64(&secret.public_key()),
        signing_key: SigningKey::from(secret),
        enc_sign_private_key,
    })
}

/// Seals an existing signing key again for this identity (fresh IV), e.g. after the identity key was replaced.
pub fn seal_signing_key(id_secret: &SecretKey, id_pub_b64: &str, signing_key: &SigningKey) -> Result<String, Error> {
    let key = self_key(id_secret, id_pub_b64)?;
    let secret = SecretKey::from(signing_key.as_nonzero_scalar());
    Ok(keys::seal_aad(&key, &pkcs8_der(&secret), SIGN_KEY_AAD))
}

/// e2ee.js unwrapSigningKey(myPriv, myPub, encSignPrivateKey).
pub fn unwrap_signing_key(
    id_secret: &SecretKey,
    id_pub_b64: &str,
    enc_sign_private_key: &str,
) -> Result<SigningKey, Error> {
    let key = self_key(id_secret, id_pub_b64)?;
    let pkcs8 = keys::open_sealed_aad(&key, enc_sign_private_key, SIGN_KEY_AAD)?;
    Ok(SigningKey::from(secret_from_pkcs8(&pkcs8)?))
}

/// The signing key's published public half (base64 SPKI, the same canonical form as identity keys).
pub fn sign_public_key_b64(signing_key: &SigningKey) -> String {
    public_key_b64(&(*signing_key.verifying_key()).into())
}

/// e2ee.js sign(signKey, text): base64 of the 64-byte r || s. (WebCrypto signs with a random nonce, this with the
/// deterministic one of RFC 6979: both are valid signatures and verify the same.)
pub fn sign(signing_key: &SigningKey, text: &str) -> String {
    let sig: Signature = signing_key.sign(text.as_bytes());
    b64(&sig.to_bytes())
}

/// e2ee.js verify(signPub, text, sig): false for anything that is not a valid r || s signature by this key over the
/// text (DER, wrong length, r or s zero or not below n, a key that does not import). A high S verifies.
pub fn verify(sign_pub_b64: &str, text: &str, sig_b64: &str) -> bool {
    if sign_pub_b64.is_empty() || sig_b64.is_empty() {
        return false;
    }
    let (Ok(key), Ok(sig)) = (unb64(sign_pub_b64), unb64(sig_b64)) else { return false };
    let Ok(vk) = VerifyingKey::from_public_key_der(&key) else { return false };
    let Ok(sig) = Signature::from_slice(&sig) else { return false };
    vk.verify(text.as_bytes(), &sig).is_ok()
}

/// e2ee.js verifyAny(): the first of the keys (best first) that made the signature, as its index.
pub fn verify_any(sign_pubs: &[&str], text: &str, sig_b64: &str) -> Option<usize> {
    sign_pubs.iter().position(|k| verify(k, text, sig_b64))
}

/// The text a published ML-KEM key is signed as (e2ee.js pqKeyText).
pub fn pq_key_text(user_id: &str, public_key: &str, pq_public_key: &str) -> String {
    format!("hearth-pq-key-v1|{user_id}|{public_key}|{pq_public_key}")
}

/// e2ee.js signPqKey().
pub fn sign_pq_key(signing_key: &SigningKey, user_id: &str, public_key: &str, pq_public_key: &str) -> String {
    sign(signing_key, &pq_key_text(user_id, public_key, pq_public_key))
}

/// e2ee.js verifyPqKey(): which of the signing keys (best first) signed this ML-KEM key for this account and identity
/// key, or None. The key itself must pass the size and modulus check, and the identity key must be given.
pub fn verify_pq_key(
    sign_pubs: &[&str],
    user_id: &str,
    public_key: &str,
    pq_public_key: &str,
    sig_b64: &str,
) -> Option<usize> {
    if !dm::is_pq_public_key(pq_public_key) || public_key.is_empty() {
        return None;
    }
    verify_any(sign_pubs, &pq_key_text(user_id, public_key, pq_public_key), sig_b64)
}

/// What a new signing key signs when it is uploaded (secure.js): "hearth-sign-key|userId|identityPub|nonce".
pub fn sign_key_upload_text(user_id: &str, identity_pub: &str, nonce: &str) -> String {
    format!("hearth-sign-key|{user_id}|{identity_pub}|{nonce}")
}

/// secure.js signsFor(): whether this signing key makes signatures the listed public signing key verifies (a fresh
/// "hearth-own-key|id|<16 random bytes>" text, signed and verified).
pub fn signs_for(sign_pub_b64: &str, signing_key: &SigningKey, user_id: &str) -> bool {
    let mut nonce = [0u8; 16];
    os_fill(&mut nonce);
    let text = format!("hearth-own-key|{user_id}|{}", b64(&nonce));
    verify(sign_pub_b64, &text, &sign(signing_key, &text))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::identity::tests::{s, secret, tape};
    use crate::tests::vectors;

    #[test]
    fn sealed_signing_key_byte_for_byte() {
        let v = vectors("sign.json");
        for (name, p) in v["people"].as_object().unwrap() {
            let id = secret(s(p, "pkcs8"));
            let made =
                seal_signing_key_rng(&id, s(p, "publicKey"), secret(s(p, "signPkcs8")), &mut tape(&p["signingRand"]))
                    .unwrap();
            assert_eq!(made.enc_sign_private_key, s(p, "encSignPrivateKey"), "{name}");
            assert_eq!(made.sign_public_key, s(p, "signPublicKey"), "{name}");
            let opened = unwrap_signing_key(&id, s(p, "publicKey"), s(p, "encSignPrivateKey")).unwrap();
            assert_eq!(sign_public_key_b64(&opened), s(p, "signPublicKey"));
            assert!(signs_for(s(p, "signPublicKey"), &opened, "u"));
            let resealed = seal_signing_key(&id, s(p, "publicKey"), &opened).unwrap();
            assert_eq!(
                sign_public_key_b64(&unwrap_signing_key(&id, s(p, "publicKey"), &resealed).unwrap()),
                s(p, "signPublicKey")
            );
        }
    }

    #[test]
    fn verifies_exactly_what_webcrypto_verifies() {
        let v = vectors("sign.json");
        for c in v["signatures"].as_array().unwrap() {
            assert_eq!(
                verify(s(c, "signPublicKey"), s(c, "text"), s(c, "sig")),
                c["jsValid"].as_bool().unwrap(),
                "{}",
                s(c, "name")
            );
        }
    }

    #[test]
    fn pq_key_signatures() {
        let v = vectors("sign.json");
        for c in v["pqKey"].as_array().unwrap() {
            let pubs: Vec<&str> = c["signPubs"].as_array().unwrap().iter().map(|x| x.as_str().unwrap()).collect();
            let got = verify_pq_key(&pubs, s(c, "userId"), s(c, "publicKey"), s(c, "pqPublicKey"), s(c, "sig"));
            assert_eq!(got.map(|i| i as u64), c["jsSigner"].as_u64(), "{}", s(c, "name"));
        }
    }

    #[test]
    fn rust_signatures_verify_and_bad_ones_do_not() {
        let v = vectors("sign.json");
        let a = &v["people"]["alice"];
        let sk = unwrap_signing_key(&secret(s(a, "pkcs8")), s(a, "publicKey"), s(a, "encSignPrivateKey")).unwrap();
        let text = sign_key_upload_text("u_alice", s(a, "publicKey"), "n");
        let sig = sign(&sk, &text);
        assert_eq!(unb64(&sig).unwrap().len(), 64);
        assert!(verify(s(a, "signPublicKey"), &text, &sig));
        assert!(!verify(s(a, "signPublicKey"), &format!("{text}x"), &sig));
        assert_eq!(verify_any(&[s(&v["people"]["bob"], "signPublicKey"), s(a, "signPublicKey")], &text, &sig), Some(1));
        let pq = sign_pq_key(&sk, "u_alice", s(a, "publicKey"), s(a, "pqPublicKey"));
        assert_eq!(
            verify_pq_key(&[s(a, "signPublicKey")], "u_alice", s(a, "publicKey"), s(a, "pqPublicKey"), &pq),
            Some(0)
        );
        // Someone else's identity key cannot open the sealed signing key.
        let b = &v["people"]["bob"];
        assert!(unwrap_signing_key(&secret(s(b, "pkcs8")), s(b, "publicKey"), s(a, "encSignPrivateKey")).is_err());
        assert!(!verify("", &text, &sig) && !verify(s(a, "signPublicKey"), &text, ""));
    }

    #[test]
    fn refuses_what_e2ee_js_refuses() {
        let v = vectors("sign.json");
        for c in v["negative"].as_array().unwrap() {
            let r = unwrap_signing_key(&secret(s(c, "pkcs8")), s(c, "publicKey"), s(c, "encSignPrivateKey"));
            assert!(r.is_err(), "{}", s(c, "name"));
        }
    }
}

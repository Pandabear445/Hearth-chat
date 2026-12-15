//! The SHA-256 of a certificate's SubjectPublicKeyInfo, for the app's trust-on-first-use certificate pins (M4 A2/A3,
//! plan §12 risk 11). The app's TLS callback hands over the DER certificate the server presented; this walks just far
//! enough into it (RFC 5280: Certificate -> tbsCertificate -> subjectPublicKeyInfo) to find the SPKI's bytes and hashes
//! them whole, tag and length included, the same value as
//! `openssl x509 -pubkey -noout | openssl pkey -pubin -outform der | sha256sum` and HPKP's pin-sha256.
//!
//! A small strict DER reader instead of an X.509 crate: definite lengths only, minimal length encodings, nothing past
//! the outer SEQUENCE. It never interprets the key, the names or the signature; the system's verifier (or the pin)
//! decides about the certificate, this only says which key it carries. Fuzzed (fuzz/fuzz_targets/cert_spki.rs).

use sha2::{Digest, Sha256};

use crate::Error;

const SEQUENCE: u8 = 0x30;
const INTEGER: u8 = 0x02;
const VERSION: u8 = 0xa0; // [0] EXPLICIT, constructed

/// One DER element: its tag, the whole element (tag, length, contents) and the contents alone.
struct Tlv<'a> {
    tag: u8,
    whole: &'a [u8],
    body: &'a [u8],
}

/// Reads the element at the start of `input`; returns it and what follows.
fn tlv(input: &[u8]) -> Result<(Tlv<'_>, &[u8]), Error> {
    let bad = Error::Format("certificate DER");
    let (&tag, rest) = input.split_first().ok_or(bad.clone())?;
    // Multi-byte tags never occur in the parts read here.
    if tag & 0x1f == 0x1f {
        return Err(bad);
    }
    let (&first, mut rest) = rest.split_first().ok_or(bad.clone())?;
    let len = if first < 0x80 {
        first as usize
    } else {
        let n = (first & 0x7f) as usize;
        // 0x80 is BER's indefinite length; more than 4 length bytes is never a certificate.
        if n == 0 || n > 4 || rest.len() < n {
            return Err(bad);
        }
        let mut len = 0usize;
        for &b in &rest[..n] {
            len = (len << 8) | b as usize;
        }
        // DER: the shortest form (no leading zero byte, long form only from 128 on).
        if rest[0] == 0 || len < 0x80 {
            return Err(bad);
        }
        rest = &rest[n..];
        len
    };
    if rest.len() < len {
        return Err(bad);
    }
    let header = input.len() - rest.len();
    Ok((Tlv { tag, whole: &input[..header + len], body: &rest[..len] }, &rest[len..]))
}

fn expect<'a>(input: &'a [u8], tag: u8) -> Result<(Tlv<'a>, &'a [u8]), Error> {
    let (t, rest) = tlv(input)?;
    if t.tag != tag {
        return Err(Error::Format("certificate DER"));
    }
    Ok((t, rest))
}

/// The SubjectPublicKeyInfo element (tag and length included) of a DER X.509 certificate.
pub fn spki_der(cert: &[u8]) -> Result<&[u8], Error> {
    let (certificate, trailing) = expect(cert, SEQUENCE)?;
    if !trailing.is_empty() {
        return Err(Error::Format("certificate DER"));
    }
    let (tbs, _) = expect(certificate.body, SEQUENCE)?;
    let mut rest = tbs.body;
    // version [0] EXPLICIT (absent for v1)
    let (first, after) = tlv(rest)?;
    if first.tag == VERSION {
        rest = after;
    }
    // serialNumber, signature, issuer, validity, subject, subjectPublicKeyInfo
    let (_, r) = expect(rest, INTEGER)?;
    let (_, r) = expect(r, SEQUENCE)?;
    let (_, r) = expect(r, SEQUENCE)?;
    let (_, r) = expect(r, SEQUENCE)?;
    let (_, r) = expect(r, SEQUENCE)?;
    let (spki, _) = expect(r, SEQUENCE)?;
    // AlgorithmIdentifier SEQUENCE, then the key BIT STRING, and nothing else.
    let (_, r) = expect(spki.body, SEQUENCE)?;
    let (_, r) = expect(r, 0x03)?;
    if !r.is_empty() {
        return Err(Error::Format("certificate DER"));
    }
    Ok(spki.whole)
}

/// SHA-256 of the certificate's SubjectPublicKeyInfo.
pub fn spki_sha256(cert: &[u8]) -> Result<[u8; 32], Error> {
    Ok(Sha256::digest(spki_der(cert)?).into())
}

#[cfg(test)]
mod tests {
    use super::*;

    const P256: &[u8] = include_bytes!("../testdata/cert-p256.der");
    const RSA: &[u8] = include_bytes!("../testdata/cert-rsa2048.der");

    #[test]
    fn matches_openssl() {
        // openssl x509 -pubkey -noout | openssl pkey -pubin -outform der | sha256sum
        assert_eq!(
            hex::encode(spki_sha256(P256).unwrap()),
            "2c092fb32acab1d2820da9202df2b64bddeec5853ef2af7ffbf302d95c539ad7"
        );
        assert_eq!(
            hex::encode(spki_sha256(RSA).unwrap()),
            "2d429e267582a32a4d97e2118a177517c34de59fb3f186e7594bb49383735f5c"
        );
    }

    #[test]
    fn refuses_what_is_not_one_certificate() {
        assert!(spki_sha256(&[]).is_err());
        assert!(spki_sha256(&P256[..P256.len() - 1]).is_err());
        let mut longer = P256.to_vec();
        longer.push(0);
        assert!(spki_sha256(&longer).is_err());
        // Indefinite length (BER) is not DER.
        let mut ber = P256.to_vec();
        ber[1] = 0x80;
        assert!(spki_sha256(&ber).is_err());
        assert!(spki_sha256(b"-----BEGIN CERTIFICATE-----").is_err());
        // Every prefix and every single-byte change either fails or still finds a well-formed SPKI: never panics.
        for i in 0..P256.len() {
            let _ = spki_sha256(&P256[..i]);
            let mut c = P256.to_vec();
            c[i] ^= 0xff;
            let _ = spki_sha256(&c);
        }
    }
}

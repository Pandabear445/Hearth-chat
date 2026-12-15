//! Certificate pinning (M4 A2/A3): which public key a server's TLS certificate carries.

use flutter_rust_bridge::frb;

/// SHA-256 of the SubjectPublicKeyInfo of a DER X.509 certificate, as 64 lowercase hex digits. The app pins this per
/// origin when the person trusts a server whose certificate the system does not (trust on first use), and compares it
/// on every later connection. Err for anything that is not exactly one well-formed certificate.
#[frb(sync)]
pub fn cert_spki_sha256(der: Vec<u8>) -> Result<String, String> {
    cindrly_crypto::cert::spki_sha256(&der).map(hex_lower).map_err(|e| format!("{e:?}"))
}

fn hex_lower(b: [u8; 32]) -> String {
    b.iter().map(|x| format!("{x:02x}")).collect()
}

#[cfg(test)]
mod tests {
    #[test]
    fn hashes_a_certificate() {
        let der = include_bytes!("../../../cindrly-crypto/testdata/cert-p256.der").to_vec();
        assert_eq!(
            super::cert_spki_sha256(der).unwrap(),
            "2c092fb32acab1d2820da9202df2b64bddeec5853ef2af7ffbf302d95c539ad7"
        );
        assert!(super::cert_spki_sha256(vec![0x30, 0x00]).is_err());
    }
}

// Fixed keys the decryptor targets share (included with `include!`, not a target of its own).
#[allow(dead_code)]
fn secret(n: u8) -> p256::SecretKey {
    p256::SecretKey::from_slice(&[n; 32]).expect("a valid scalar")
}
#[allow(dead_code)]
fn public_b64(n: u8) -> String {
    cindrly_crypto::group::public_key_b64(&secret(n).public_key())
}
#[allow(dead_code)]
fn text(data: &[u8]) -> String {
    String::from_utf8_lossy(data).into_owned()
}

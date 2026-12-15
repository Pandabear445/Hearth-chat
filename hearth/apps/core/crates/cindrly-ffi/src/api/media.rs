//! Images and files to send (M4 spec §6.6): cindrly-image's resize, thumbnail and metadata removal, and attachment
//! encryption (cindrly-crypto files, e2ee.js encryptFile / decryptFile). Owned by package MESSAGES.
//!
//! The signatures were fixed by SHELL in phase A; prepare_image is cindrly-image's, the file encryption cindrly-crypto's.

/// A thumbnail made for a large image.
#[derive(Debug, Clone)]
pub struct Thumb {
    pub bytes: Vec<u8>,
    pub mime: String,
    pub w: u32,
    pub h: u32,
}

/// An image ready to encrypt and upload: resized when large, metadata always removed.
#[derive(Debug, Clone)]
pub struct PreparedImage {
    pub bytes: Vec<u8>,
    pub mime: String,
    pub w: u32,
    pub h: u32,
    pub thumb: Option<Thumb>,
}

/// media.js prepareImage, stricter (always strips metadata). Runs on a worker thread.
pub fn prepare_image(bytes: Vec<u8>, mime: String) -> Result<PreparedImage, String> {
    let p = cindrly_image::prepare_image(&bytes, &mime).map_err(|e| e.to_string())?;
    Ok(PreparedImage {
        bytes: p.image.bytes,
        mime: p.image.mime,
        w: p.image.w,
        h: p.image.h,
        thumb: p.thumb.map(|t| Thumb { bytes: t.bytes, mime: t.mime, w: t.w, h: t.h }),
    })
}

/// An encrypted file: the blob to upload, its key for the message (base64) and the blob's sha256 (hex) for the
/// resumable upload's `complete`.
pub struct SealedFile {
    pub blob: Vec<u8>,
    pub key: String,
    pub sha256: String,
}

/// e2ee.js encryptFile: a new random key and IV per file.
pub fn seal_file(plain: Vec<u8>) -> SealedFile {
    let mut f = cindrly_crypto::files::encrypt_file(&plain);
    let sha256 = cindrly_crypto::files::upload_sha256_hex(&f.blob);
    SealedFile { blob: std::mem::take(&mut f.blob), key: std::mem::take(&mut *f.k), sha256 }
}

/// e2ee.js decryptFile.
pub fn open_file(key: String, blob: Vec<u8>) -> Result<Vec<u8>, String> {
    let key = zeroize::Zeroizing::new(key);
    cindrly_crypto::files::decrypt_file(&key, &blob).map(|mut p| std::mem::take(&mut *p)).map_err(|e| format!("{e:?}"))
}

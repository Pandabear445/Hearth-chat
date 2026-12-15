// C interface of the Rust core for the iOS Notification Service Extension (core/crates/cindrly-ffi/src/nse.rs).
#ifndef CINDRLY_NSE_H
#define CINDRLY_NSE_H

#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

// Room for any output of cindrly_open_push and cindrly_open_push_notification: with an out buffer of this many bytes
// they never return -2. (A push decrypts to at most 4096 bytes, and the notification JSON is bounded below that.)
#define CINDRLY_PUSH_OUT_MAX 4096

// "cindrly-core x.y.z"; static, never freed.
const char *cindrly_core_version(void);

// Opens base64(iv):base64(ct) sealed with a 32-byte AES-256-GCM key. Returns the plaintext length written to out,
// -1 if it does not open, -2 if out is too small, -3 if an argument is null or not UTF-8.
ssize_t cindrly_open_sealed(const uint8_t *key, const char *sealed, uint8_t *out, size_t out_len);

// Decrypts a push the server encrypted to this phone (RFC 8291 aes128gcm, server/apns.js). enc: the APNs payload's
// "enc" (standard base64; base64url and missing padding are accepted). private_key: the phone's raw 32-byte P-256 push
// key; auth: its 16-byte auth secret (both from the shared Keychain). Writes the plaintext push JSON to out and
// returns its length; -1 if it does not decrypt, -2 if out is too small (never with CINDRLY_PUSH_OUT_MAX bytes), -3 if
// an argument is null or not UTF-8, -4 if enc is not base64, not an aes128gcm body or decrypts to more than
// CINDRLY_PUSH_OUT_MAX bytes, -5 if the keys are not valid.
ssize_t cindrly_open_push(const uint8_t *private_key, const uint8_t *auth, const char *enc, uint8_t *out, size_t out_len);

// cindrly_open_push, then the app's rules for reading and showing it (PushPayload, PushPolicy) at now_ms (ms since
// 1970). Writes UTF-8 JSON {"title","body","tag","url","ring","missedCall","publicText"}: an empty title means keep
// the alert's own, url is always an address inside the app. Returns its length (at most CINDRLY_PUSH_OUT_MAX), the
// codes of cindrly_open_push, or -6
// if it decrypted but is not a Cindrly push (show the alert as it came).
ssize_t cindrly_open_push_notification(const uint8_t *private_key, const uint8_t *auth, const char *enc, int64_t now_ms,
                                       uint8_t *out, size_t out_len);

#ifdef __cplusplus
}
#endif

#endif

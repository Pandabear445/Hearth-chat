// C interface of the Rust core for the iOS Notification Service Extension (core/crates/cindrly-ffi/src/nse.rs).
#ifndef CINDRLY_NSE_H
#define CINDRLY_NSE_H

#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

// "cindrly-core x.y.z"; static, never freed.
const char *cindrly_core_version(void);

// Opens base64(iv):base64(ct) sealed with a 32-byte AES-256-GCM key. Returns the plaintext length written to out,
// -1 if it does not open, -2 if out is too small, -3 if an argument is null or not UTF-8.
ssize_t cindrly_open_sealed(const uint8_t *key, const char *sealed, uint8_t *out, size_t out_len);

#ifdef __cplusplus
}
#endif

#endif

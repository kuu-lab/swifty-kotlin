#ifndef KSWIFTK_SHA256_H
#define KSWIFTK_SHA256_H

#include <stddef.h>
#include <stdint.h>

// One-shot SHA-256 (FIPS 180-4) for compiler-side content fingerprints.
// Kept dependency-free so debug (unoptimized) compiler builds do not pay the
// cost of a byte-at-a-time pure-Swift fallback on artifact-sized inputs.
// `data` may be NULL when `length` is 0. `digest` receives 32 bytes.
void kswiftk_sha256(const uint8_t *data, size_t length, uint8_t digest[32]);

// Hash bytes from the descriptor's current offset through EOF, without closing
// or reopening it. chunkSize must be 1...65536. Returns 1 on success; on read
// failure (other than retried EINTR) or unrepresentable length returns 0
// without writing the digest.
int kswiftk_sha256_fd(int descriptor, size_t chunkSize, uint8_t digest[32]);

// Legacy SHA-1 checksum compatibility only. `data` may be NULL for length 0.
// `digest` receives 20 bytes; not suitable for collision-resistant authentication.
void kswiftk_sha1(const uint8_t *data, size_t length, uint8_t digest[20]);

#endif

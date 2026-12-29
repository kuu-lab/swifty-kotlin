#include "CSHA256.h"

#include <string.h>

/* SHA-1 (FIPS 180-4), only for verifying legacy repository checksums.
 * This is not a collision-resistant authentication primitive. */
static uint32_t rotl32(uint32_t value, unsigned int bits) {
    return (value << bits) | (value >> (32U - bits));
}

static void compressSHA1Block(uint32_t state[5], const uint8_t block[64]) {
    uint32_t schedule[80];
    for (int i = 0; i < 16; i++) {
        const uint8_t *p = block + i * 4;
        schedule[i] = ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16)
            | ((uint32_t)p[2] << 8) | (uint32_t)p[3];
    }
    for (int i = 16; i < 80; i++) {
        schedule[i] = rotl32(schedule[i - 3] ^ schedule[i - 8]
            ^ schedule[i - 14] ^ schedule[i - 16], 1);
    }

    uint32_t a = state[0], b = state[1], c = state[2];
    uint32_t d = state[3], e = state[4];
    for (int i = 0; i < 80; i++) {
        uint32_t f, k;
        if (i < 20) {
            f = (b & c) | (~b & d);
            k = 0x5A827999U;
        } else if (i < 40) {
            f = b ^ c ^ d;
            k = 0x6ED9EBA1U;
        } else if (i < 60) {
            f = (b & c) | (b & d) | (c & d);
            k = 0x8F1BBCDCU;
        } else {
            f = b ^ c ^ d;
            k = 0xCA62C1D6U;
        }
        uint32_t next = rotl32(a, 5) + f + e + k + schedule[i];
        e = d;
        d = c;
        c = rotl32(b, 30);
        b = a;
        a = next;
    }
    state[0] += a;
    state[1] += b;
    state[2] += c;
    state[3] += d;
    state[4] += e;
}

void kswiftk_sha1(const uint8_t *data, size_t length, uint8_t digest[20]) {
    uint32_t state[5] = {
        0x67452301U, 0xEFCDAB89U, 0x98BADCFEU, 0x10325476U, 0xC3D2E1F0U
    };
    size_t offset = 0;
    while (length - offset >= 64) {
        compressSHA1Block(state, data + offset);
        offset += 64;
    }

    // Same bounded tail construction as the existing SHA-256 implementation.
    uint8_t tail[128];
    memset(tail, 0, sizeof(tail));
    size_t remaining = length - offset;
    if (remaining > 0) {
        memcpy(tail, data + offset, remaining);
    }
    tail[remaining] = 0x80U;
    size_t paddedBlocks = remaining < 56 ? 1 : 2;
    uint64_t bitLength = (uint64_t)length * 8U;
    for (int i = 0; i < 8; i++) {
        tail[paddedBlocks * 64 - 1 - i] = (uint8_t)(bitLength >> (8 * i));
    }
    compressSHA1Block(state, tail);
    if (paddedBlocks == 2) {
        compressSHA1Block(state, tail + 64);
    }

    for (int i = 0; i < 5; i++) {
        digest[i * 4] = (uint8_t)(state[i] >> 24);
        digest[i * 4 + 1] = (uint8_t)(state[i] >> 16);
        digest[i * 4 + 2] = (uint8_t)(state[i] >> 8);
        digest[i * 4 + 3] = (uint8_t)state[i];
    }
}

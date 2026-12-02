#include "runtime_abi.h"

void *kk_string_from_utf8(const uint8_t *ptr, int32_t len) {
    return len == 6 ? (void *)ptr : NULL;
}

uint8_t *__kk_string_normalize_flat(
    const uint8_t * _Nullable receiverData, intptr_t receiverLength,
    intptr_t receiverByteCount, intptr_t receiverHash, intptr_t formTagRaw,
    intptr_t * _Nullable outLength, intptr_t * _Nullable outByteCount,
    intptr_t * _Nullable outHash
) {
    if (receiverLength != 10 || receiverByteCount != 11 || receiverHash != 12 || formTagRaw != 13) {
        return NULL;
    }
    if (outLength) *outLength = receiverLength;
    if (outByteCount) *outByteCount = receiverByteCount;
    if (outHash) *outHash = receiverHash;
    return (uint8_t *)receiverData;
}

intptr_t __kk_string_toInt_radix_flat(
    const uint8_t * _Nullable data, intptr_t length, intptr_t byteCount,
    intptr_t hash, intptr_t radix, intptr_t * _Nullable outThrown
) {
    if (data || length != 1 || byteCount != 2 || hash != 3 || radix != 4) {
        return 0;
    }
    if (outThrown) *outThrown = 19;
    return 23;
}

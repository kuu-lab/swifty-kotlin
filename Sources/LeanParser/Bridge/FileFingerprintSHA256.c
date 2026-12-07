#include "../BridgeSupport.h"
#include <string.h>

typedef struct {
    const uint8_t *bytes;
    size_t count;
} file_sha256_input;

extern lean_object *kswiftk_lean_file_sha256_digest(size_t context, size_t count);

uint8_t kswiftk_lean_file_sha256_read_byte(size_t context, size_t index) {
    const file_sha256_input *input = (const file_sha256_input *)context;
    return index < input->count ? input->bytes[index] : 0;
}

uint32_t kswiftk_lean_file_sha256_read_word(size_t context, size_t index) {
    const file_sha256_input *input = (const file_sha256_input *)context;
    if (index > input->count || input->count - index < 4) return 0;
    const uint8_t *bytes = input->bytes + index;
    return ((uint32_t)bytes[0] << 24) | ((uint32_t)bytes[1] << 16) |
        ((uint32_t)bytes[2] << 8) | (uint32_t)bytes[3];
}

int32_t kswiftk_lean_file_sha256(const uint8_t *bytes, size_t count, uint8_t *output) {
    if ((count != 0 && bytes == NULL) || output == NULL || !kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    file_sha256_input input = {.bytes = bytes, .count = count};
    lean_object *digest = kswiftk_lean_file_sha256_digest((size_t)&input, count);
    bool valid = lean_sarray_size(digest) == 32;
    if (valid) memcpy(output, lean_sarray_cptr(digest), 32);
    lean_dec(digest);
    return valid;
}

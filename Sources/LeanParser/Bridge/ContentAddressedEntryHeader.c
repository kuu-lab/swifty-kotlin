#include "../BridgeSupport.h"
#include <stdlib.h>
#include <string.h>

extern size_t kswiftk_lean_cas_compute_header_prefix_size(size_t count);
extern size_t kswiftk_lean_cas_compute_payload_offset(lean_obj_arg header);
extern uint8_t kswiftk_lean_cas_compute_digest_match(lean_obj_arg header, lean_obj_arg digest);
extern lean_object *kswiftk_lean_cas_compute_header(lean_obj_arg digest);

static lean_object *cas_bytes(const uint8_t *bytes, size_t count) {
    lean_object *input = lean_alloc_sarray(1, count, count);
    if (count != 0) memcpy(lean_sarray_cptr(input), bytes, count);
    return input;
}

size_t kswiftk_lean_cas_scan_header(const uint8_t *entry, size_t count) {
    if (!kswiftk_lean_bridge_prepare_thread()) return SIZE_MAX;
    size_t prefix_size = kswiftk_lean_cas_compute_header_prefix_size(count);
    return kswiftk_lean_cas_compute_payload_offset(cas_bytes(entry, prefix_size));
}

int32_t kswiftk_lean_cas_digest_matches(const uint8_t *header, size_t header_count,
                                       const uint8_t *digest, size_t digest_count) {
    if (!kswiftk_lean_bridge_prepare_thread()) return -1;
    return kswiftk_lean_cas_compute_digest_match(cas_bytes(header, header_count),
                                               cas_bytes(digest, digest_count));
}

uint8_t *kswiftk_lean_cas_encode_header(const uint8_t *digest, size_t digest_count, size_t *written) {
    if (!kswiftk_lean_bridge_prepare_thread()) return NULL;
    lean_object *header = kswiftk_lean_cas_compute_header(cas_bytes(digest, digest_count));
    size_t count = lean_sarray_size(header);
    uint8_t *bytes = count == 0 ? NULL : malloc(count);
    if (bytes != NULL) {
        memcpy(bytes, lean_sarray_cptr(header), count);
        *written = count;
    }
    lean_dec(header);
    return bytes;
}

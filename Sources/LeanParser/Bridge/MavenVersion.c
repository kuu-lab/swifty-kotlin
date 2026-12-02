#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_maven_version_compute(
    size_t left, size_t left_size, size_t right, size_t right_size, lean_object *world);

uint64_t kswiftk_lean_maven_version_read_word(size_t buffer, size_t index) {
    return ((const uint64_t *)buffer)[index];
}

uint64_t kswiftk_lean_parser_compare_maven_versions(
    const uint64_t *left, size_t left_size, const uint64_t *right, size_t right_size
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_maven_version_compute(
        (size_t)left, left_size, (size_t)right, right_size, lean_io_mk_world()));
}

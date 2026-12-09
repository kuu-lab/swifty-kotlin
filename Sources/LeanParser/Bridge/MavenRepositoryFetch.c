#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_maven_repository_cache_decision(
    uint8_t has_artifact, uint8_t has_marker, uint8_t offline, lean_object *world);
extern lean_object *kswiftk_lean_maven_repository_search_decision(
    uint8_t found, uint8_t has_next, lean_obj_arg suffix, lean_object *world);

uint64_t kswiftk_lean_maven_repository_cache(uint8_t has_artifact, uint8_t has_marker, uint8_t offline) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_maven_repository_cache_decision(
        has_artifact, has_marker, offline, lean_io_mk_world()));
}

uint64_t kswiftk_lean_maven_repository_search(
    uint8_t found, uint8_t has_next, const uint8_t *suffix, size_t suffix_size) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;
    const char *utf8 = suffix_size == 0 ? "" : (const char *)suffix;
    lean_object *text = lean_mk_string_from_bytes_unchecked(utf8, suffix_size);
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_maven_repository_search_decision(
        found, has_next, text, lean_io_mk_world()));
}

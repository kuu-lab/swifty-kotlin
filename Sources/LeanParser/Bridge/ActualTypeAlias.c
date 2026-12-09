#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_actual_typealias_target(size_t, uint32_t, uint8_t, lean_object *);
extern lean_object *kswiftk_lean_actual_typealias_member(size_t, uint32_t, uint8_t, uint32_t, uint8_t, lean_object *);

typedef uint64_t (*actual_typealias_lookup_fn)(void *, uint8_t, uint32_t);

typedef struct {
    void *swift_context;
    actual_typealias_lookup_fn read;
} actual_typealias_lookup;

lean_object *kswiftk_lean_actual_typealias_lookup(size_t context, uint8_t field, uint32_t id, lean_object *world) {
    (void)world;
    actual_typealias_lookup *lookup = (actual_typealias_lookup *)context;
    return lean_io_result_mk_ok(lean_box_uint64(lookup->read(lookup->swift_context, field, id)));
}

uint64_t kswiftk_lean_parser_actual_typealias_target(void *swift_context, actual_typealias_lookup_fn read,
                                                     uint32_t start, uint8_t resolve_member_owner) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;
    actual_typealias_lookup lookup = { .swift_context = swift_context, .read = read };
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_actual_typealias_target((size_t)&lookup, start, resolve_member_owner, lean_io_mk_world()));
}

uint64_t kswiftk_lean_parser_actual_typealias_member(void *swift_context, actual_typealias_lookup_fn read,
                                                     uint32_t owner, uint8_t expected_kind, uint32_t candidate,
                                                     uint8_t kind) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;
    actual_typealias_lookup lookup = { .swift_context = swift_context, .read = read };
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_actual_typealias_member((size_t)&lookup, owner, expected_kind, candidate, kind, lean_io_mk_world()));
}

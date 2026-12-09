#include "../BridgeSupport.h"

typedef uint64_t (*sam_query_fn)(void *, uint8_t, uint64_t, uint64_t);

typedef struct {
    const uint64_t *concrete_keys;
    void *swift_context;
    sam_query_fn query;
} sam_context;

extern lean_object *kswiftk_lean_sam_compute(size_t context, size_t concrete_count,
                                           size_t candidate_count, lean_object *world);

uint64_t kswiftk_lean_sam_read_concrete_key(size_t context, size_t index) {
    return ((sam_context *)context)->concrete_keys[index];
}

lean_object *kswiftk_lean_sam_query(size_t context, uint8_t kind, uint64_t first,
                                  uint64_t second, lean_object *world) {
    (void)world;
    sam_context *io = (sam_context *)context;
    return lean_io_result_mk_ok(lean_box_uint64(io->query(io->swift_context, kind, first, second)));
}

uint64_t kswiftk_lean_parser_effective_sam(const uint64_t *concrete_keys, size_t concrete_count,
                                         size_t candidate_count, void *swift_context,
                                         sam_query_fn query) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    sam_context context = { .concrete_keys = concrete_keys, .swift_context = swift_context, .query = query };
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_sam_compute((size_t)&context, concrete_count, candidate_count, lean_io_mk_world()));
}

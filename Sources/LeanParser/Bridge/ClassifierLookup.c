#include "../BridgeSupport.h"

typedef uint8_t (*classifier_lookup_query_fn)(const void *, uint8_t);

typedef struct {
    const void *state;
    classifier_lookup_query_fn query;
} classifier_lookup_callbacks;

extern lean_object *kswiftk_lean_classifier_lookup_compute(size_t context, lean_object *world);

lean_object *kswiftk_lean_classifier_lookup_query(size_t context, uint8_t operation, lean_object *world) {
    (void)world;
    const classifier_lookup_callbacks *callbacks = (const classifier_lookup_callbacks *)context;
    return lean_io_result_mk_ok(lean_box(callbacks->query(callbacks->state, operation)));
}

uint64_t kswiftk_lean_parser_classifier_lookup(const void *state, classifier_lookup_query_fn query) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    classifier_lookup_callbacks callbacks = {.state = state, .query = query};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_classifier_lookup_compute((size_t)&callbacks, lean_io_mk_world()));
}

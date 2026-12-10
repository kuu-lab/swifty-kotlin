#include "../BridgeSupport.h"

typedef uint64_t (*annotation_symbol_query_fn)(void *, uint8_t, size_t, size_t);

typedef struct {
    void *state;
    annotation_symbol_query_fn query;
} annotation_symbol_callbacks;

extern lean_object *kswiftk_lean_annotation_symbol_resolve(
    size_t context, size_t package_depth, size_t owner_count, size_t import_count,
    uint8_t qualified, uint8_t allow_global_short_name, lean_object *world);

lean_object *kswiftk_lean_annotation_symbol_query(
    size_t context, uint8_t operation, size_t index, size_t depth, lean_object *world) {
    (void)world;
    annotation_symbol_callbacks *callbacks = (annotation_symbol_callbacks *)context;
    return lean_io_result_mk_ok(lean_box_uint64(callbacks->query(callbacks->state, operation, index, depth)));
}

uint64_t kswiftk_lean_parser_resolve_annotation_symbol(
    void *state, annotation_symbol_query_fn query, size_t package_depth, size_t owner_count,
    size_t import_count, uint8_t qualified, uint8_t allow_global_short_name) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    annotation_symbol_callbacks callbacks = {.state = state, .query = query};
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_annotation_symbol_resolve(
        (size_t)&callbacks, package_depth, owner_count, import_count,
        qualified, allow_global_short_name, lean_io_mk_world()));
}

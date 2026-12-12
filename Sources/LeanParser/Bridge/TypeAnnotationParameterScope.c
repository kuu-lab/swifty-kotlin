#include "../BridgeSupport.h"

typedef uint64_t (*type_annotation_scope_query)(void *, uint8_t, uint64_t);
typedef void (*type_annotation_scope_emit)(void *, uint32_t, uint32_t);

typedef struct {
    void *state;
    type_annotation_scope_query query;
    type_annotation_scope_emit emit;
} type_annotation_scope_callbacks;

extern lean_object *kswiftk_lean_type_annotation_scope_compute(
    size_t context, uint32_t first, lean_object *world);

lean_object *kswiftk_lean_type_annotation_scope_query(
    size_t context, uint8_t operation, uint64_t index, lean_object *world) {
    (void)world;
    type_annotation_scope_callbacks *callbacks = (type_annotation_scope_callbacks *)context;
    return lean_io_result_mk_ok(lean_box_uint64(callbacks->query(callbacks->state, operation, index)));
}

lean_object *kswiftk_lean_type_annotation_scope_emit(
    size_t context, uint32_t name, uint32_t symbol, lean_object *world) {
    (void)world;
    type_annotation_scope_callbacks *callbacks = (type_annotation_scope_callbacks *)context;
    callbacks->emit(callbacks->state, name, symbol);
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_type_annotation_parameter_scope(
    void *state, type_annotation_scope_query query, type_annotation_scope_emit emit, uint32_t first) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    type_annotation_scope_callbacks callbacks = {.state = state, .query = query, .emit = emit};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_type_annotation_scope_compute((size_t)&callbacks, first, lean_io_mk_world()));
}

#include "../BridgeSupport.h"

typedef void (*append_dependency_fn)(void *, uint32_t, uint8_t);
typedef void (*scan_dependencies_fn)(void *, uint32_t, void *, append_dependency_fn);
typedef void (*emit_snapshot_fn)(void *, uint32_t);

typedef struct {
    void *state;
    scan_dependencies_fn scan;
} snapshot_callbacks;

extern lean_object *kswiftk_lean_inline_snapshot_schedule(size_t context, lean_object *roots,
                                                         lean_object *world);

static void append_dependency(void *output, uint32_t symbol, uint8_t is_bodyless_call) {
    lean_object **edges = output;
    lean_object *edge = lean_alloc_ctor(0, 2, 0);
    lean_ctor_set(edge, 0, lean_box_uint32(symbol));
    lean_ctor_set(edge, 1, lean_box(is_bodyless_call != 0));
    *edges = lean_array_push(*edges, edge);
}

lean_object *kswiftk_lean_inline_snapshot_read_dependencies(
    size_t context, uint32_t symbol, lean_object *world) {
    (void)world;
    snapshot_callbacks *callbacks = (snapshot_callbacks *)context;
    lean_object *edges = lean_mk_empty_array();
    callbacks->scan(callbacks->state, symbol, &edges, append_dependency);
    return lean_io_result_mk_ok(edges);
}

uint8_t kswiftk_lean_parser_inline_snapshot_schedule(
    const uint32_t *roots, size_t count, void *state,
    scan_dependencies_fn scan, emit_snapshot_fn emit) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    lean_object *input = lean_mk_empty_array_with_capacity(lean_box(count));
    for (size_t i = 0; i < count; ++i) {
        input = lean_array_push(input, lean_box_uint32(roots[i]));
    }
    snapshot_callbacks callbacks = {.state = state, .scan = scan};
    lean_object *result = kswiftk_lean_inline_snapshot_schedule(
        (size_t)&callbacks, input, lean_io_mk_world());
    if (!lean_io_result_is_ok(result)) {
        lean_dec_ref(result);
        return 0;
    }
    lean_object *order = lean_io_result_get_value(result);
    for (size_t i = 0; i < lean_array_size(order); ++i) {
        emit(state, lean_unbox_uint32(lean_array_get_core(order, i)));
    }
    lean_dec_ref(result);
    return 1;
}

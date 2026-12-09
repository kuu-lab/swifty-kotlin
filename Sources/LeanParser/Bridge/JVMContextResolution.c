#include "../BridgeSupport.h"

typedef struct {
    void *state;
    uint8_t (*probe)(void *, uint8_t, size_t);
} jvm_context_probe;

extern lean_object *kswiftk_lean_jvm_context_resolution_compute(
    size_t context, uint8_t has_bound_symbol, size_t scope_count, size_t implicit_count, lean_object *world);

lean_object *kswiftk_lean_jvm_context_probe(size_t context, uint8_t kind, size_t index, lean_object *world) {
    (void)world;
    jvm_context_probe *probe = (jvm_context_probe *)context;
    return lean_io_result_mk_ok(lean_box(probe->probe(probe->state, kind, index)));
}

uint64_t kswiftk_lean_parser_jvm_context_resolution(
    void *state, uint8_t (*probe)(void *, uint8_t, size_t),
    uint8_t has_bound_symbol, size_t scope_count, size_t implicit_count
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    jvm_context_probe context = {.state = state, .probe = probe};
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_jvm_context_resolution_compute(
        (size_t)&context, has_bound_symbol, scope_count, implicit_count, lean_io_mk_world()));
}

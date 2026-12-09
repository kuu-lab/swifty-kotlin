#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_array_component_project(uint64_t word, uint32_t any_type);
extern lean_object *kswiftk_lean_array_component_plan(size_t context, uint32_t input, uint32_t any_type,
                                                     uint8_t use_reified, lean_object *world);

typedef struct {
    void *swift_context;
    uint64_t (*query)(void *context, uint8_t operation, uint32_t id);
    void (*emit)(void *context, uint8_t reified, uint32_t id);
} array_component_io;

lean_object *kswiftk_lean_array_component_query(size_t context, uint8_t operation, uint32_t id, lean_object *world) {
    (void)world;
    array_component_io *io = (array_component_io *)context;
    return lean_io_result_mk_ok(lean_box_uint64(io->query(io->swift_context, operation, id)));
}

lean_object *kswiftk_lean_array_component_emit(size_t context, uint8_t reified, uint32_t id, lean_object *world) {
    (void)world;
    array_component_io *io = (array_component_io *)context;
    io->emit(io->swift_context, reified, id);
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_array_component_project(uint64_t word, uint32_t any_type) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_array_component_project(word, any_type);
}

int32_t kswiftk_lean_parser_array_component_plan(void *swift_context, uint32_t input, uint32_t any_type,
                                               uint8_t use_reified,
                                               uint64_t (*query)(void *, uint8_t, uint32_t),
                                               void (*emit)(void *, uint8_t, uint32_t)) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    array_component_io io = {.swift_context = swift_context, .query = query, .emit = emit};
    lean_object *result = kswiftk_lean_array_component_plan((size_t)&io, input, any_type, use_reified,
                                                           lean_io_mk_world());
    bool ok = lean_io_result_is_ok(result);
    lean_dec_ref(result);
    return ok;
}

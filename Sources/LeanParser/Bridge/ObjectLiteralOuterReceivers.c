#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_object_outer_compute(size_t context, uint64_t enclosing, uint64_t implicit,
                                                      lean_object *world);

typedef struct {
    void *swift_context;
    uint64_t (*read)(void *, uint8_t, uint32_t);
    void (*emit)(void *, uint8_t, uint32_t);
} object_outer_io;

lean_object *kswiftk_lean_object_outer_read(size_t context, uint8_t operation, uint32_t value, lean_object *world) {
    (void)world;
    object_outer_io *io = (object_outer_io *)context;
    return lean_io_result_mk_ok(lean_box_uint64(io->read(io->swift_context, operation, value)));
}

lean_object *kswiftk_lean_object_outer_emit(size_t context, uint8_t kind, uint32_t value, lean_object *world) {
    (void)world;
    object_outer_io *io = (object_outer_io *)context;
    io->emit(io->swift_context, kind, value);
    return lean_io_result_mk_ok(lean_box(0));
}

int32_t kswiftk_lean_parser_object_literal_outer_receivers(
    uint64_t enclosing, uint64_t implicit, void *swift_context,
    uint64_t (*read)(void *, uint8_t, uint32_t), void (*emit)(void *, uint8_t, uint32_t)) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    object_outer_io io = {.swift_context = swift_context, .read = read, .emit = emit};
    lean_object *result = kswiftk_lean_object_outer_compute((size_t)&io, enclosing, implicit, lean_io_mk_world());
    bool ok = lean_io_result_is_ok(result);
    lean_dec_ref(result);
    return ok;
}

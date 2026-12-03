#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_nominal_layout_compute(size_t context, size_t root_count,
                                                      uint64_t max_depth, uint64_t max_types,
                                                      lean_object *world);
typedef struct {
    const uint32_t *roots;
    void *swift_context;
    size_t (*load_parents)(void *context, uint32_t node);
    uint32_t (*read_parent)(void *context, size_t index);
    void (*emit)(void *context, uint8_t kind, uint32_t node);
} nominal_layout_io;

uint32_t kswiftk_lean_nominal_layout_read_root(size_t context, size_t index) {
    nominal_layout_io *io = (nominal_layout_io *)context;
    return io->roots[index];
}

lean_object *kswiftk_lean_nominal_layout_load_parents(size_t context, uint32_t node, lean_object *world) {
    (void)world;
    nominal_layout_io *io = (nominal_layout_io *)context;
    return lean_io_result_mk_ok(lean_box_usize(io->load_parents(io->swift_context, node)));
}

lean_object *kswiftk_lean_nominal_layout_read_parent(size_t context, size_t index, lean_object *world) {
    (void)world;
    nominal_layout_io *io = (nominal_layout_io *)context;
    return lean_io_result_mk_ok(lean_box_uint32(io->read_parent(io->swift_context, index)));
}

lean_object *kswiftk_lean_nominal_layout_emit(size_t context, uint8_t kind, uint32_t node, lean_object *world) {
    (void)world;
    nominal_layout_io *io = (nominal_layout_io *)context;
    io->emit(io->swift_context, kind, node);
    return lean_io_result_mk_ok(lean_box(0));
}

int32_t kswiftk_lean_parser_nominal_layout_order(const uint32_t *roots, size_t root_count,
                                               uint64_t max_depth, uint64_t max_types,
                                               void *swift_context,
                                               size_t (*load_parents)(void *, uint32_t),
                                               uint32_t (*read_parent)(void *, size_t),
                                               void (*emit)(void *, uint8_t, uint32_t)) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    nominal_layout_io io = {
        .roots = roots, .swift_context = swift_context, .load_parents = load_parents,
        .read_parent = read_parent, .emit = emit,
    };
    lean_object *result = kswiftk_lean_nominal_layout_compute((size_t)&io, root_count, max_depth, max_types,
                                                            lean_io_mk_world());
    bool ok = lean_io_result_is_ok(result);
    lean_dec_ref(result);
    return ok;
}


#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_type_variable_search(size_t context, uint32_t root, lean_object *world);

typedef struct {
    void *swift_context;
    uint64_t (*load_node)(void *context, uint32_t node);
    uint32_t (*read_child)(void *context, size_t index);
} type_variable_search_io;

lean_object *kswiftk_lean_type_variable_load_node(size_t context, uint32_t node, lean_object *world) {
    (void)world;
    type_variable_search_io *io = (type_variable_search_io *)context;
    return lean_io_result_mk_ok(lean_box_uint64(io->load_node(io->swift_context, node)));
}

lean_object *kswiftk_lean_type_variable_read_child(size_t context, size_t index, lean_object *world) {
    (void)world;
    type_variable_search_io *io = (type_variable_search_io *)context;
    return lean_io_result_mk_ok(lean_box_uint32(io->read_child(io->swift_context, index)));
}

int32_t kswiftk_lean_parser_contains_type_variable(
    uint32_t root, void *swift_context,
    uint64_t (*load_node)(void *, uint32_t), uint32_t (*read_child)(void *, size_t)
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return -1;
    }
    type_variable_search_io io = {swift_context, load_node, read_child};
    lean_object *result = kswiftk_lean_type_variable_search((size_t)&io, root, lean_io_mk_world());
    int32_t matches = lean_io_result_is_ok(result) ? (int32_t)lean_unbox(lean_io_result_get_value(result)) : -1;
    lean_dec_ref(result);
    return matches;
}

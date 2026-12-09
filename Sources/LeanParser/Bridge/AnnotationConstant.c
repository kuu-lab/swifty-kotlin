#include "../BridgeSupport.h"

typedef uint64_t (*read_annotation_node_fn)(const void *, uint32_t);
typedef uint32_t (*read_annotation_argument_fn)(const void *, uint32_t, size_t);

typedef struct {
    const void *state;
    read_annotation_node_fn read_node;
    read_annotation_argument_fn read_argument;
} annotation_constant_callbacks;

extern lean_object *kswiftk_lean_annotation_constant_compute(
    size_t context, uint32_t root, lean_object *world);

lean_object *kswiftk_lean_annotation_constant_read_node(size_t context, uint32_t id, lean_object *world) {
    const annotation_constant_callbacks *callbacks = (const annotation_constant_callbacks *)context;
    return lean_io_result_mk_ok(lean_box_uint64(callbacks->read_node(callbacks->state, id)));
}

lean_object *kswiftk_lean_annotation_constant_read_argument(
    size_t context, uint32_t id, size_t index, lean_object *world
) {
    const annotation_constant_callbacks *callbacks = (const annotation_constant_callbacks *)context;
    return lean_io_result_mk_ok(lean_box_uint32(callbacks->read_argument(callbacks->state, id, index)));
}

uint64_t kswiftk_lean_parser_annotation_constant(
    uint32_t root, const void *state, read_annotation_node_fn read_node, read_annotation_argument_fn read_argument
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    const annotation_constant_callbacks callbacks = {state, read_node, read_argument};
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_annotation_constant_compute(
        (size_t)&callbacks, root, lean_io_mk_world()));
}

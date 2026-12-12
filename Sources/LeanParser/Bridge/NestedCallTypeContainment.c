#include "../BridgeSupport.h"

extern uint8_t kswiftk_lean_nested_call_type_contains_compute(
    size_t context, uint32_t root, uint8_t target, uint64_t depth);

typedef uint64_t (*nested_call_type_node_fn)(const void *, uint32_t);
typedef uint64_t (*nested_call_type_child_fn)(const void *, uint32_t, size_t);

typedef struct {
    const void *swift_context;
    nested_call_type_node_fn read_node;
    nested_call_type_child_fn read_child;
} nested_call_type_io;

uint64_t kswiftk_lean_nested_call_type_read_node(size_t context, uint32_t type) {
    const nested_call_type_io *io = (const nested_call_type_io *)context;
    return io->read_node(io->swift_context, type);
}

uint64_t kswiftk_lean_nested_call_type_read_child(size_t context, uint32_t type, size_t index) {
    const nested_call_type_io *io = (const nested_call_type_io *)context;
    return io->read_child(io->swift_context, type, index);
}

uint8_t kswiftk_lean_parser_nested_call_type_contains(
    const void *context, uint32_t root, uint8_t target, uint64_t depth,
    nested_call_type_node_fn read_node, nested_call_type_child_fn read_child) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT8_MAX;
    }
    nested_call_type_io io = {
        .swift_context = context, .read_node = read_node, .read_child = read_child,
    };
    return kswiftk_lean_nested_call_type_contains_compute((size_t)&io, root, target, depth);
}

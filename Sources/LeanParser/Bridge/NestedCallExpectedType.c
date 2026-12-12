#include "../BridgeSupport.h"

typedef uint64_t (*nested_call_shape_fn)(void *, uint32_t);
typedef uint64_t (*nested_call_argument_fn)(void *, uint32_t, size_t);
typedef uint8_t (*nested_call_linked_hash_map_fn)(void *);
typedef void (*nested_call_emit_argument_fn)(void *, uint32_t);

typedef struct {
    void *state;
    nested_call_shape_fn read_shape;
    nested_call_argument_fn read_argument;
    nested_call_linked_hash_map_fn is_linked_hash_map;
    nested_call_emit_argument_fn emit_argument;
} nested_call_callbacks;

extern lean_object *kswiftk_lean_nested_call_expected_compute(
    size_t context, uint8_t mode, uint32_t original, uint32_t expected, lean_object *world);

lean_object *kswiftk_lean_nested_call_expected_shape(
    size_t context, uint32_t type, lean_object *world) {
    (void)world;
    const nested_call_callbacks *callbacks = (const nested_call_callbacks *)context;
    return lean_io_result_mk_ok(lean_box_uint64(callbacks->read_shape(callbacks->state, type)));
}

lean_object *kswiftk_lean_nested_call_expected_argument(
    size_t context, uint32_t type, size_t index, lean_object *world) {
    (void)world;
    const nested_call_callbacks *callbacks = (const nested_call_callbacks *)context;
    return lean_io_result_mk_ok(lean_box_uint64(callbacks->read_argument(callbacks->state, type, index)));
}

lean_object *kswiftk_lean_nested_call_expected_is_linked_hash_map(size_t context, lean_object *world) {
    (void)world;
    const nested_call_callbacks *callbacks = (const nested_call_callbacks *)context;
    return lean_io_result_mk_ok(lean_box(callbacks->is_linked_hash_map(callbacks->state)));
}

lean_object *kswiftk_lean_nested_call_expected_emit_invariant_argument(
    size_t context, uint32_t type, lean_object *world) {
    (void)world;
    const nested_call_callbacks *callbacks = (const nested_call_callbacks *)context;
    callbacks->emit_argument(callbacks->state, type);
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_nested_call_expected_type(
    uint8_t mode, uint32_t original, uint32_t expected, void *state,
    nested_call_shape_fn read_shape, nested_call_argument_fn read_argument,
    nested_call_linked_hash_map_fn is_linked_hash_map, nested_call_emit_argument_fn emit_argument
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    const nested_call_callbacks callbacks = {state, read_shape, read_argument, is_linked_hash_map, emit_argument};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_nested_call_expected_compute((size_t)&callbacks, mode, original, expected, lean_io_mk_world()));
}

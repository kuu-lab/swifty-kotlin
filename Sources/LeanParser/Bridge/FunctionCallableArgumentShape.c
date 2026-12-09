#include "../BridgeSupport.h"

typedef uint8_t (*function_callable_dispatch_match)(const void *);
typedef uint8_t (*function_callable_argument_probe)(
    const void *, uint64_t, uint8_t, uint64_t *, uint64_t *);

typedef struct {
    const void *state;
    function_callable_dispatch_match dispatch_matches;
    function_callable_argument_probe probe;
} function_callable_shape_callbacks;

extern lean_object *kswiftk_lean_function_callable_shape_accepts(
    size_t context, uint8_t site, uint8_t has_receiver, uint8_t non_null, uint8_t has_type_arguments,
    uint8_t has_labels, uint8_t has_spread, uint64_t parameter_count, uint64_t inferred_count,
    uint64_t argument_count, lean_object *world);
extern uint8_t kswiftk_lean_function_callable_shape_argument_accepts(
    uint8_t tag, uint64_t first, uint64_t second);

lean_object *kswiftk_lean_function_callable_shape_dispatch_matches(size_t context, lean_object *world) {
    (void)world;
    const function_callable_shape_callbacks *callbacks = (const function_callable_shape_callbacks *)context;
    return lean_io_result_mk_ok(lean_box(callbacks->dispatch_matches(callbacks->state)));
}

lean_object *kswiftk_lean_function_callable_shape_probe_argument(
    size_t context, uint64_t index, uint8_t receiver_is_explicit, lean_object *world) {
    (void)world;
    const function_callable_shape_callbacks *callbacks = (const function_callable_shape_callbacks *)context;
    uint64_t first = 0;
    uint64_t second = 0;
    uint8_t tag = callbacks->probe(callbacks->state, index, receiver_is_explicit, &first, &second);
    return lean_io_result_mk_ok(lean_box(kswiftk_lean_function_callable_shape_argument_accepts(tag, first, second)));
}

uint64_t kswiftk_lean_parser_function_callable_shape_accepts(
    const void *state, function_callable_dispatch_match dispatch_matches, function_callable_argument_probe probe,
    uint8_t site, uint8_t has_receiver, uint8_t non_null, uint8_t has_type_arguments, uint8_t has_labels,
    uint8_t has_spread, uint64_t parameter_count, uint64_t inferred_count, uint64_t argument_count) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    function_callable_shape_callbacks callbacks = {.state = state, .dispatch_matches = dispatch_matches, .probe = probe};
    lean_object *result = kswiftk_lean_function_callable_shape_accepts(
        (size_t)&callbacks, site, has_receiver, non_null, has_type_arguments, has_labels, has_spread,
        parameter_count, inferred_count, argument_count, lean_io_mk_world());
    return kswiftk_lean_bridge_unpack_uint64(result);
}

#include "../BridgeSupport.h"

typedef uint8_t (*signature_query_fn)(void *, uint8_t, size_t);

typedef struct {
    void *state;
    signature_query_fn query;
} signature_callbacks;

extern lean_object *kswiftk_lean_match_expect_actual_function_signature(
    size_t context, size_t expect_count, size_t actual_count, uint8_t defer_return_type,
    lean_object *world);

lean_object *kswiftk_lean_query_expect_actual_function_signature(
    size_t context, uint8_t stage, size_t index, lean_object *world) {
    (void)world;
    signature_callbacks *callbacks = (signature_callbacks *)context;
    return lean_io_result_mk_ok(lean_box(callbacks->query(callbacks->state, stage, index)));
}

uint8_t kswiftk_lean_parser_match_expect_actual_function_signature(
    void *state, signature_query_fn query, size_t expect_count, size_t actual_count,
    uint8_t defer_return_type) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT8_MAX;
    }
    signature_callbacks callbacks = {.state = state, .query = query};
    lean_object *result = kswiftk_lean_match_expect_actual_function_signature(
        (size_t)&callbacks, expect_count, actual_count, defer_return_type, lean_io_mk_world());
    if (!lean_io_result_is_ok(result)) {
        lean_dec(result);
        return UINT8_MAX;
    }
    uint8_t matched = lean_unbox(lean_io_result_get_value(result));
    lean_dec(result);
    return matched;
}

#include "../BridgeSupport.h"

typedef uint8_t (*nominal_invoke_tier_query)(const void *, uint8_t);

typedef struct {
    const void *state;
    nominal_invoke_tier_query query;
} nominal_invoke_callbacks;

extern lean_object *kswiftk_lean_nominal_invoke_select_tier(size_t context, lean_object *world);
extern uint8_t kswiftk_lean_nominal_invoke_lambda_matches_arity(uint64_t arity, uint64_t expected,
                                                              uint8_t has_expected, uint8_t accepts_unknown);

lean_object *kswiftk_lean_nominal_invoke_read_tier(size_t context, uint8_t tier, lean_object *world) {
    (void)world;
    const nominal_invoke_callbacks *callbacks = (const nominal_invoke_callbacks *)context;
    return lean_io_result_mk_ok(lean_box(callbacks->query(callbacks->state, tier)));
}

uint64_t kswiftk_lean_parser_nominal_invoke_select_tier(const void *state, nominal_invoke_tier_query query) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    nominal_invoke_callbacks callbacks = {.state = state, .query = query};
    lean_object *result = kswiftk_lean_nominal_invoke_select_tier((size_t)&callbacks, lean_io_mk_world());
    return kswiftk_lean_bridge_unpack_uint64(result);
}

uint8_t kswiftk_lean_parser_nominal_invoke_lambda_matches_arity(uint64_t arity, uint64_t expected,
                                                             uint8_t has_expected, uint8_t accepts_unknown) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT8_MAX;
    }
    return kswiftk_lean_nominal_invoke_lambda_matches_arity(arity, expected, has_expected, accepts_unknown);
}

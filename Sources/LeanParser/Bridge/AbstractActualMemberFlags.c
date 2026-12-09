#include "../BridgeSupport.h"

typedef size_t (*member_query_fn)(void *, uint8_t, size_t, size_t);

typedef struct {
    void *state;
    member_query_fn query;
} member_callbacks;

extern lean_object *kswiftk_lean_inherit_abstract_actual_member_flags(
    size_t context, uint8_t expect_class, uint8_t actual_class, uint8_t expect_abstract,
    uint8_t actual_abstract, lean_object *world);

lean_object *kswiftk_lean_query_abstract_actual_member_flags(
    size_t context, uint8_t stage, size_t expected, size_t actual, lean_object *world) {
    (void)world;
    member_callbacks *callbacks = (member_callbacks *)context;
    return lean_io_result_mk_ok(lean_box_usize(callbacks->query(callbacks->state, stage, expected, actual)));
}

uint8_t kswiftk_lean_parser_inherit_abstract_actual_member_flags(
    void *state, member_query_fn query, uint8_t expect_class, uint8_t actual_class,
    uint8_t expect_abstract, uint8_t actual_abstract) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    member_callbacks callbacks = {.state = state, .query = query};
    lean_object *result = kswiftk_lean_inherit_abstract_actual_member_flags(
        (size_t)&callbacks, expect_class, actual_class, expect_abstract, actual_abstract, lean_io_mk_world());
    uint8_t succeeded = lean_io_result_is_ok(result);
    lean_dec(result);
    return succeeded;
}

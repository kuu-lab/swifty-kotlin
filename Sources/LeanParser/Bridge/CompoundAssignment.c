#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_compound_assignment_scan(size_t context, size_t count, lean_object *world);
extern uint8_t kswiftk_lean_compound_assignment_plan(uint8_t lhs, uint8_t allow_member_assign,
    uint8_t explicit_call, uint8_t has_type_arguments, uint8_t has_arguments, uint8_t has_indexed_operand);

uint64_t kswiftk_lean_parser_scan_compound_assignment(void *state, read_token_fn read_token, size_t count) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {.state = state, .read_token = read_token};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_compound_assignment_scan((size_t)&callbacks, count, lean_io_mk_world()));
}

uint8_t kswiftk_lean_parser_plan_compound_assignment(uint8_t lhs, uint8_t allow_member_assign,
    uint8_t explicit_call, uint8_t has_type_arguments, uint8_t has_arguments, uint8_t has_indexed_operand) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT8_MAX;
    }
    return kswiftk_lean_compound_assignment_plan(lhs, allow_member_assign, explicit_call,
        has_type_arguments, has_arguments, has_indexed_operand);
}

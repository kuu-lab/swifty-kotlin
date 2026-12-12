#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_when_coverage_input_selection_from_scalars(
    uint8_t condition_kind, uint8_t condition_value, uint8_t condition_type_is_boolean,
    uint8_t checks_subject, uint8_t has_target_type, uint8_t is_negated,
    uint8_t is_guarded, lean_object *world);

int32_t kswiftk_lean_parser_when_coverage_input_selection(
    uint8_t condition_kind, uint8_t condition_value, uint8_t condition_type_is_boolean,
    uint8_t checks_subject, uint8_t has_target_type, uint8_t is_negated,
    uint8_t is_guarded) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return -1;
    }
    lean_object *result = kswiftk_lean_when_coverage_input_selection_from_scalars(
        condition_kind, condition_value, condition_type_is_boolean, checks_subject,
        has_target_type, is_negated, is_guarded, lean_io_mk_world());
    if (!lean_io_result_is_ok(result)) {
        lean_dec_ref(result);
        return -1;
    }
    uint64_t actions = lean_unbox_uint64(lean_io_result_get_value(result));
    lean_dec_ref(result);
    return actions <= UINT8_MAX ? (int32_t)actions : -1;
}

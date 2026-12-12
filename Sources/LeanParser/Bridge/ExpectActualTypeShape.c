#include "../BridgeSupport.h"

extern uint8_t kswiftk_lean_match_expect_actual_type_shape(lean_object *words);

uint8_t kswiftk_lean_parser_match_expect_actual_type_shape(const uint64_t *input, size_t count) {
    if (!kswiftk_lean_bridge_prepare_thread() || (count != 0 && input == NULL)) {
        return UINT8_MAX;
    }

    lean_object *words = lean_mk_empty_array_with_capacity(lean_usize_to_nat(count));
    for (size_t index = 0; index < count; index++) {
        words = lean_array_push(words, lean_box_uint64(input[index]));
    }
    uint8_t matched = kswiftk_lean_match_expect_actual_type_shape(words);
    return matched <= 1 ? matched : UINT8_MAX;
}

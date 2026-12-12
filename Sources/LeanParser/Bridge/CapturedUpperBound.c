#include "../BridgeSupport.h"
#include <string.h>

extern uint8_t kswiftk_lean_evaluate_captured_upper_bound(lean_obj_arg bytes, uint8_t position);

uint8_t kswiftk_lean_parser_captured_upper_bound(const uint8_t *bytes, size_t count, uint8_t position) {
    if (!kswiftk_lean_bridge_prepare_thread()) return 2;
    lean_object *input = lean_alloc_sarray(1, count, count);
    if (count != 0) memcpy(lean_sarray_cptr(input), bytes, count);
    return kswiftk_lean_evaluate_captured_upper_bound(input, position);
}

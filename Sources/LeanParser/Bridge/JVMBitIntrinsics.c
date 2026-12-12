#include "../BridgeSupport.h"

extern uint8_t kswiftk_lean_jvm_select_bit_intrinsic(
    lean_object *callee, size_t callee_parts, uint8_t origin, uint8_t receiver,
    lean_object *companion, size_t companion_parts, size_t argument_count, uint8_t spread);

uint8_t kswiftk_lean_parser_jvm_bit_intrinsic(
    const char *callee, size_t callee_length, size_t callee_parts, uint8_t origin, uint8_t receiver,
    const char *companion, size_t companion_length, size_t companion_parts, size_t argument_count, uint8_t spread) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT8_MAX;
    lean_object *callee_name = lean_mk_string_from_bytes_unchecked(callee_length ? callee : "", callee_length);
    lean_object *companion_name = lean_mk_string_from_bytes_unchecked(companion_length ? companion : "", companion_length);
    return kswiftk_lean_jvm_select_bit_intrinsic(callee_name, callee_parts, origin, receiver,
                                                  companion_name, companion_parts, argument_count, spread);
}

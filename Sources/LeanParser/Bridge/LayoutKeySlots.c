#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_layout_key_slots_parse(size_t buffer, size_t count, uint8_t separator);

uint8_t kswiftk_lean_layout_key_slots_byte_at(size_t buffer, size_t index) {
    return ((const uint8_t *)buffer)[index];
}

uint64_t kswiftk_lean_parser_layout_key_slots_parse(const uint8_t *bytes, size_t count,
                                                     uint8_t separator,
                                                     uint64_t *output, size_t capacity) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    lean_object *result = kswiftk_lean_layout_key_slots_parse((size_t)bytes, count, separator);
    size_t words = lean_array_size(result);
    if (words > capacity) {
        lean_dec_ref(result);
        return UINT64_MAX;
    }
    for (size_t index = 0; index < words; ++index) {
        output[index] = lean_usize_of_nat(lean_array_get_core(result, index));
    }
    lean_dec_ref(result);
    return words;
}

extern uint8_t kswiftk_lean_imported_nominal_layout_validate(size_t buffer, size_t count,
                                                             size_t maximum, uint8_t kind);

uint8_t kswiftk_lean_parser_imported_nominal_layout_validate(const uint8_t *bytes, size_t count,
                                                              size_t maximum, uint8_t kind) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT8_MAX;
    }
    return kswiftk_lean_imported_nominal_layout_validate((size_t)bytes, count, maximum, kind);
}

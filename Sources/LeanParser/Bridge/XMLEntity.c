#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_xml_entity_decode(size_t buffer, size_t count, size_t start);

uint32_t kswiftk_lean_xml_entity_scalar_at(size_t buffer, size_t index) {
    return ((const uint32_t *)buffer)[index];
}

uint64_t kswiftk_lean_parser_xml_entity_decode(const uint32_t *scalars, size_t count, size_t start,
                                                uint64_t *output, size_t capacity) {
    if (!kswiftk_lean_bridge_prepare_thread() || capacity < 3) {
        return UINT64_MAX;
    }
    lean_object *result = kswiftk_lean_xml_entity_decode((size_t)scalars, count, start);
    if (lean_array_size(result) != 3) {
        lean_dec_ref(result);
        return UINT64_MAX;
    }
    for (size_t index = 0; index < 3; ++index) {
        output[index] = lean_usize_of_nat(lean_array_get_core(result, index));
    }
    lean_dec_ref(result);
    return 3;
}

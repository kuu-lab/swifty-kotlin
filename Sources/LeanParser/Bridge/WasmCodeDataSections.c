#include "../BridgeSupport.h"
#include <string.h>

extern lean_object *kswiftk_lean_wasm_code_data_encode(uint8_t section, lean_object *words, lean_object *payload);

size_t kswiftk_lean_parser_wasm_code_data_sections(
    uint8_t section, const uint64_t *words, size_t word_count, const uint8_t *payload,
    size_t payload_count, uint8_t *output, size_t capacity) {
    if (!kswiftk_lean_bridge_prepare_thread()) return SIZE_MAX;

    lean_object *metadata = lean_alloc_array(word_count, word_count);
    for (size_t i = 0; i < word_count; ++i) {
        lean_array_set_core(metadata, i, lean_box_uint64(words[i]));
    }
    lean_object *input = lean_alloc_sarray(1, payload_count, payload_count);
    if (payload_count != 0) memcpy(lean_sarray_cptr(input), payload, payload_count);

    lean_object *result = kswiftk_lean_wasm_code_data_encode(section, metadata, input);
    if (lean_is_scalar(result)) return SIZE_MAX;

    lean_object *encoded = lean_ctor_get(result, 0);
    size_t count = lean_sarray_size(encoded);
    if (count != 0 && count <= capacity) memcpy(output, lean_sarray_cptr(encoded), count);
    lean_dec_ref(result);
    return count <= capacity ? count : SIZE_MAX;
}

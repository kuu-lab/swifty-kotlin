#include "../BridgeSupport.h"
#include <stdlib.h>

extern lean_object *kswiftk_lean_jvm_metadata_strings_compute(lean_obj_arg input);

uint64_t *kswiftk_lean_parser_jvm_metadata_strings(const uint64_t *words, size_t count, size_t *written) {
    if (!kswiftk_lean_bridge_prepare_thread()) return NULL;

    lean_object *input = lean_alloc_array(count, count);
    for (size_t i = 0; i < count; ++i) {
        lean_array_set_core(input, i, lean_uint64_to_nat(words[i]));
    }
    lean_object *result = kswiftk_lean_jvm_metadata_strings_compute(input);
    if (lean_is_scalar(result)) return NULL;

    lean_object *values = lean_ctor_get(result, 0);
    size_t size = lean_array_size(values);
    uint64_t *output = calloc(size == 0 ? 1 : size, sizeof(uint64_t));
    if (output != NULL) {
        for (size_t i = 0; i < size; ++i) {
            output[i] = lean_uint64_of_nat(lean_array_get_core(values, i));
        }
        *written = size;
    }
    lean_dec(result);
    return output;
}

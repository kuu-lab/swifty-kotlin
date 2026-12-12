#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_klib_dependency_order(lean_object *words, size_t empty_name,
                                                     size_t stdlib_name, uint8_t stdlib_present);

size_t kswiftk_lean_parser_klib_dependency_order(const size_t *words, size_t count, size_t empty_name,
                                               size_t stdlib_name, uint8_t stdlib_present,
                                               size_t *output, size_t capacity) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    lean_object *input = lean_mk_empty_array_with_capacity(lean_usize_to_nat(count));
    for (size_t index = 0; index < count; index++) {
        input = lean_array_push(input, lean_usize_to_nat(words[index]));
    }
    lean_object *result = kswiftk_lean_klib_dependency_order(input, empty_name, stdlib_name, stdlib_present);
    size_t written = lean_array_size(result);
    if (written > capacity) {
        lean_dec_ref(result);
        return 0;
    }
    for (size_t index = 0; index < written; index++) {
        output[index] = lean_usize_of_nat(lean_array_get_core(result, index));
    }
    lean_dec_ref(result);
    return written;
}

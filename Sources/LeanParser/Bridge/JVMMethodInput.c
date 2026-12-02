#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_jvm_method_input_round_trip(lean_object *input);

size_t kswiftk_lean_parser_jvm_method_input(const uint64_t *input, size_t count,
                                             uint64_t *output, size_t capacity) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    lean_object *words = lean_mk_empty_array_with_capacity(lean_usize_to_nat(count));
    for (size_t index = 0; index < count; index++) {
        words = lean_array_push(words, lean_uint64_to_nat(input[index]));
    }
    lean_object *result = kswiftk_lean_jvm_method_input_round_trip(words);
    if (lean_is_scalar(result)) {
        return 0;
    }
    lean_object *encoded = lean_ctor_get(result, 0);
    size_t written = lean_array_size(encoded);
    if (written > capacity) {
        lean_dec_ref(result);
        return 0;
    }
    for (size_t index = 0; index < written; index++) {
        output[index] = lean_uint64_of_nat(lean_array_get_core(encoded, index));
    }
    lean_dec_ref(result);
    return written;
}


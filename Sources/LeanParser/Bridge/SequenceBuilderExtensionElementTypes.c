#include "../BridgeSupport.h"
#include <stdint.h>

extern lean_object *kswiftk_lean_sequence_builder_extension_element_types(lean_object *builder,
                                                                          lean_object *events,
                                                                          lean_object *world);

size_t kswiftk_lean_parser_sequence_builder_extension_element_types(uint64_t builder,
                                                                     const uint64_t *input,
                                                                     size_t input_count,
                                                                     uint64_t *output,
                                                                     size_t capacity) {
    if (!kswiftk_lean_bridge_prepare_thread() || (input_count != 0 && input == NULL)
        || (capacity != 0 && output == NULL)) {
        return SIZE_MAX;
    }
    lean_object *events = lean_mk_empty_array_with_capacity(lean_usize_to_nat(input_count));
    for (size_t index = 0; index < input_count; index++) {
        events = lean_array_push(events, lean_uint64_to_nat(input[index]));
    }
    lean_object *result = kswiftk_lean_sequence_builder_extension_element_types(
        lean_uint64_to_nat(builder), events, lean_io_mk_world());
    if (!lean_io_result_is_ok(result)) {
        lean_dec_ref(result);
        return SIZE_MAX;
    }
    lean_object *types = lean_io_result_get_value(result);
    size_t count = lean_array_size(types);
    if (count > capacity) {
        lean_dec_ref(result);
        return SIZE_MAX;
    }
    for (size_t index = 0; index < count; index++) {
        output[index] = lean_uint64_of_nat(lean_array_get_core(types, index));
    }
    lean_dec_ref(result);
    return count;
}

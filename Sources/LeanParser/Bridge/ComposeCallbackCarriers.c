#include "../BridgeSupport.h"

extern uint8_t kswiftk_lean_compose_callback_carriers_compute(
    lean_obj_arg descriptors, lean_obj_arg callbacks, size_t leading);

int32_t kswiftk_lean_parser_matches_compose_callback_carriers(
    const char *bytes, const size_t *offsets, size_t descriptor_count,
    const size_t *callback_indices, size_t callback_count, size_t leading
) {
    if (!kswiftk_lean_bridge_prepare_thread()) return -1;

    lean_object *descriptors = lean_mk_empty_array_with_capacity(lean_usize_to_nat(descriptor_count));
    for (size_t i = 0; i < descriptor_count; ++i) {
        lean_object *descriptor = lean_mk_string_from_bytes_unchecked(bytes + offsets[i], offsets[i + 1] - offsets[i]);
        descriptors = lean_array_push(descriptors, descriptor);
    }

    lean_object *callbacks = lean_mk_empty_array_with_capacity(lean_usize_to_nat(callback_count));
    for (size_t i = 0; i < callback_count; ++i) {
        callbacks = lean_array_push(callbacks, lean_usize_to_nat(callback_indices[i]));
    }

    return kswiftk_lean_compose_callback_carriers_compute(descriptors, callbacks, leading);
}

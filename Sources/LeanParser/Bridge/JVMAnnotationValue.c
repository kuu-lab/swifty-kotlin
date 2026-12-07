#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_jvm_annotation_value_compute(size_t context, size_t count, uint8_t skip);
extern uint64_t kswiftk_lean_jvm_annotation_constant_compute(size_t context, size_t count, uint8_t wide);

typedef void (*emit_annotation_entry_fn)(void *, uint64_t);

uint8_t kswiftk_lean_jvm_annotation_byte_at(size_t context, size_t index) {
    return ((const uint8_t *)context)[index];
}

size_t kswiftk_lean_parser_jvm_annotation_value(
    const uint8_t *bytes, size_t count, uint8_t skip, void *output, emit_annotation_entry_fn emit
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return SIZE_MAX;
    }
    lean_object *result = kswiftk_lean_jvm_annotation_value_compute((size_t)bytes, count, skip);
    if (lean_is_scalar(result)) {
        return 0;
    }
    lean_object *pair = lean_ctor_get(result, 0);
    size_t consumed = lean_usize_of_nat(lean_ctor_get(pair, 0));
    lean_object *entries = lean_ctor_get(pair, 1);
    size_t entry_count = lean_array_size(entries);
    for (size_t index = 0; index < entry_count; ++index) {
        emit(output, lean_unbox_uint64(lean_array_get_core(entries, index)));
    }
    lean_dec_ref(result);
    return consumed;
}

uint8_t kswiftk_lean_parser_jvm_annotation_constant(
    const uint8_t *bytes, size_t count, uint8_t wide, uint64_t *output
) {
    if (count != (wide ? 8 : 4) || !kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    *output = kswiftk_lean_jvm_annotation_constant_compute((size_t)bytes, count, wide);
    return 1;
}

#include "../BridgeSupport.h"
#include <string.h>

extern lean_object *kswiftk_lean_content_addressed_key_encode(lean_obj_arg parts);

typedef void (*emit_material_fn)(void *, const uint8_t *, size_t);

// The offsets table has one entry per part and ends with the total byte count.
int32_t kswiftk_lean_parser_content_addressed_key_material(
    const uint8_t *bytes, size_t size, const size_t *offsets, size_t offset_count,
    void *context, emit_material_fn emit
) {
    if (offset_count == 0 || offsets[0] != 0 || offsets[offset_count - 1] != size) {
        return 0;
    }
    size_t part_count = offset_count - 1;
    for (size_t i = 0; i < part_count; ++i) {
        if (offsets[i] > offsets[i + 1]) return 0;
    }
    if (!kswiftk_lean_bridge_prepare_thread()) return 0;

    lean_object *parts = lean_alloc_array(part_count, part_count);
    for (size_t i = 0; i < part_count; ++i) {
        size_t length = offsets[i + 1] - offsets[i];
        lean_object *part = lean_alloc_sarray(1, length, length);
        if (length != 0) memcpy(lean_sarray_cptr(part), bytes + offsets[i], length);
        lean_array_set_core(parts, i, part);
    }

    lean_object *material = kswiftk_lean_content_addressed_key_encode(parts);
    emit(context, lean_sarray_cptr(material), lean_sarray_size(material));
    lean_dec(material);
    return 1;
}

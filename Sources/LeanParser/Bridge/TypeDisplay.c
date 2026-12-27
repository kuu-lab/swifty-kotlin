#include "../BridgeSupport.h"
#include <stdlib.h>
#include <string.h>

uint8_t *kswiftk_lean_type_display(const uint64_t *nodes, size_t node_word_count,
                                 const uint8_t *names, size_t name_size, size_t *output_size) {
    if (output_size == NULL || (node_word_count != 0 && nodes == NULL) ||
        (name_size != 0 && names == NULL)) return NULL;
    if (!kswiftk_lean_bridge_prepare_thread()) return NULL;
    lean_object *words = lean_mk_empty_array_with_capacity(lean_usize_to_nat(node_word_count));
    for (size_t index = 0; index < node_word_count; ++index) {
        words = lean_array_push(words, lean_uint64_to_nat(nodes[index]));
    }
    lean_object *bytes = lean_alloc_sarray(1, name_size, name_size);
    if (name_size != 0) memcpy(lean_sarray_cptr(bytes), names, name_size);
    lean_object *result = kswiftk_lean_type_display_compute(words, bytes);
    if (lean_is_scalar(result)) {
        lean_dec(result);
        return NULL;
    }

    lean_object *rendered = lean_ctor_get(result, 0);
    size_t size = lean_string_size(rendered);
    uint8_t *output = malloc(size);
    if (output != NULL) {
        memcpy(output, lean_string_cstr(rendered), size);
        *output_size = size - 1;
    }
    lean_dec(result);
    return output;
}

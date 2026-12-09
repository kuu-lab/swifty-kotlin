#include "../BridgeSupport.h"
#include <stdlib.h>
#include <string.h>

extern lean_object *kswiftk_lean_declaration_identifier_spans(lean_obj_arg bytes);

size_t *kswiftk_lean_parser_declaration_identifier_spans(const uint8_t *bytes, size_t count,
                                                        size_t *span_count) {
    if (!kswiftk_lean_bridge_prepare_thread()) return NULL;
    lean_object *input = lean_alloc_sarray(1, count, count);
    if (count != 0) memcpy(lean_sarray_cptr(input), bytes, count);
    lean_object *spans = kswiftk_lean_declaration_identifier_spans(input);

    size_t size = lean_array_size(spans);
    size_t *output = calloc(size == 0 ? 1 : size, 2 * sizeof(size_t));
    if (output != NULL) {
        for (size_t i = 0; i < size; ++i) {
            lean_object *span = lean_array_get_core(spans, i);
            output[2 * i] = lean_usize_of_nat(lean_ctor_get(span, 0));
            output[2 * i + 1] = lean_usize_of_nat(lean_ctor_get(span, 1));
        }
        *span_count = size;
    }
    lean_dec(spans);
    return output;
}

#include "../BridgeSupport.h"
#include <stdlib.h>
#include <string.h>

extern lean_object *kswiftk_lean_android_xml_escape_compute(lean_obj_arg input);

uint8_t *kswiftk_lean_parser_android_xml_escape(const uint8_t *bytes, size_t count,
                                               size_t *output_count) {
    if (!kswiftk_lean_bridge_prepare_thread()) return NULL;

    lean_object *input = lean_alloc_sarray(1, count, count);
    if (count != 0) memcpy(lean_sarray_cptr(input), bytes, count);
    lean_object *escaped = kswiftk_lean_android_xml_escape_compute(input);
    size_t size = lean_sarray_size(escaped);
    uint8_t *output = malloc(size == 0 ? 1 : size);
    if (output != NULL) {
        if (size != 0) memcpy(output, lean_sarray_cptr(escaped), size);
        *output_count = size;
    }
    lean_dec(escaped);
    return output;
}

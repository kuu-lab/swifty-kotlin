#include "../BridgeSupport.h"
#include <string.h>

extern lean_object *kswiftk_lean_normalize_raw_string_line_endings(lean_obj_arg bytes);

// The caller supplies space for count output bytes. Normalization can only shrink the input.
size_t kswiftk_lean_parser_normalize_raw_string_line_endings(
    const uint8_t *bytes, size_t count, uint8_t *output
) {
    if (!kswiftk_lean_bridge_prepare_thread()) return SIZE_MAX;

    lean_object *input = lean_alloc_sarray(1, count, count);
    if (count != 0) memcpy(lean_sarray_cptr(input), bytes, count);
    lean_object *normalized = kswiftk_lean_normalize_raw_string_line_endings(input);
    size_t written = lean_sarray_size(normalized);
    if (written > count) {
        lean_dec(normalized);
        return SIZE_MAX;
    }
    if (written != 0) memcpy(output, lean_sarray_cptr(normalized), written);
    lean_dec(normalized);
    return written;
}

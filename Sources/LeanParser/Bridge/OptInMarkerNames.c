#include "../BridgeSupport.h"
#include <string.h>

extern lean_object *kswiftk_lean_opt_in_marker_names(lean_obj_arg text);

size_t kswiftk_lean_parser_scan_opt_in_marker_names(const uint8_t *input, size_t length,
                                                   uint8_t *output) {
    if (!kswiftk_lean_bridge_prepare_thread()) return SIZE_MAX;
    lean_object *text = lean_mk_string_from_bytes_unchecked((const char *)input, length);
    lean_object *names = kswiftk_lean_opt_in_marker_names(text);
    size_t count = lean_string_size(names) - 1;
    if (count != 0 && count <= length) memcpy(output, lean_string_cstr(names), count);
    lean_dec(names);
    return count <= length ? count : SIZE_MAX;
}

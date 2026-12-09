#include "../BridgeSupport.h"
#include <stdlib.h>
#include <string.h>

extern lean_obj_res kswiftk_lean_diagnostic_json_quote(lean_obj_arg text);

uint8_t *kswiftk_lean_parser_quote_diagnostic_json(
    const uint8_t *bytes, size_t count, size_t *written) {
    if (!kswiftk_lean_bridge_prepare_thread()) return NULL;

    const char *utf8 = count == 0 ? "" : (const char *)bytes;
    lean_object *text = lean_mk_string_from_bytes_unchecked(utf8, count);
    lean_object *quoted = kswiftk_lean_diagnostic_json_quote(text);
    size_t length = lean_string_size(quoted) - 1;
    uint8_t *output = malloc(length);
    if (output != NULL) {
        memcpy(output, lean_string_cstr(quoted), length);
        *written = length;
    }
    lean_dec(quoted);
    return output;
}

#include "../BridgeSupport.h"
#include <string.h>

extern lean_object *kswiftk_lean_kclass_supertypes_joined(
    uint8_t kind, lean_object *strings, lean_object *class_flags);

size_t kswiftk_lean_parser_kclass_supertypes(
    uint8_t kind, const char *bytes, const size_t *lengths,
    const uint8_t *class_flags, size_t entry_count, char *output, size_t capacity) {
    if (!kswiftk_lean_bridge_prepare_thread()) return SIZE_MAX;

    size_t string_count = 2 + entry_count * 3;
    lean_object *strings = lean_mk_empty_array_with_capacity(lean_box(string_count));
    for (size_t i = 0; i < string_count; ++i) {
        size_t length = lengths[i];
        lean_object *string = lean_mk_string_from_bytes_unchecked(bytes, length);
        strings = lean_array_push(strings, string);
        bytes += length;
    }

    lean_object *flags = lean_alloc_sarray(1, entry_count, entry_count);
    if (entry_count != 0) memcpy(lean_sarray_cptr(flags), class_flags, entry_count);
    lean_object *result = kswiftk_lean_kclass_supertypes_joined(kind, strings, flags);
    size_t count = lean_string_size(result) - 1;
    if (count <= capacity) memcpy(output, lean_string_cstr(result), count);
    lean_dec_ref(result);
    return count <= capacity ? count : SIZE_MAX;
}

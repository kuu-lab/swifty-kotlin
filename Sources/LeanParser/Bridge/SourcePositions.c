#include "../BridgeSupport.h"
#include <stdlib.h>
#include <string.h>

extern lean_object *kswiftk_lean_source_compute_line_starts(lean_obj_arg bytes);
extern lean_object *kswiftk_lean_source_compute_window(size_t context, size_t count, size_t file_size,
                                                      lean_obj_arg coordinate, lean_obj_arg character,
                                                      uint8_t by_line);
extern lean_object *kswiftk_lean_source_compute_column(lean_obj_arg text, lean_obj_arg character,
                                                      uint8_t to_utf8);

size_t *kswiftk_lean_source_line_starts(const uint8_t *bytes, size_t count, size_t *line_count) {
    if (!kswiftk_lean_bridge_prepare_thread()) return NULL;
    lean_object *input = lean_alloc_sarray(1, count, count);
    if (count != 0) memcpy(lean_sarray_cptr(input), bytes, count);
    lean_object *starts = kswiftk_lean_source_compute_line_starts(input);

    size_t size = lean_array_size(starts);
    size_t *output = calloc(size, sizeof(size_t));
    if (output != NULL) {
        for (size_t i = 0; i < size; ++i) {
            output[i] = lean_usize_of_nat(lean_array_get_core(starts, i));
        }
        *line_count = size;
    }
    lean_dec(starts);
    return output;
}

typedef struct {
    const size_t *starts;
    size_t count;
} source_line_index;

size_t kswiftk_lean_source_read_line_start(size_t context, size_t index) {
    const source_line_index *input = (const source_line_index *)context;
    return index < input->count ? input->starts[index] : 0;
}

int32_t kswiftk_lean_source_window(const size_t *starts, size_t count, size_t file_size,
                                  intptr_t coordinate, intptr_t character, uint8_t by_line,
                                  size_t *line, size_t *start, size_t *stop) {
    if (!kswiftk_lean_bridge_prepare_thread()) return 0;
    source_line_index index = {.starts = starts, .count = count};
    lean_object *position = lean_int64_to_int(coordinate);
    lean_object *window = kswiftk_lean_source_compute_window((size_t)&index, count, file_size, position,
                                                            lean_int64_to_int(character), by_line);
    *line = lean_usize_of_nat(lean_ctor_get(window, 0));
    *start = lean_usize_of_nat(lean_ctor_get(window, 1));
    *stop = lean_usize_of_nat(lean_ctor_get(window, 2));
    lean_dec_ref(window);
    return 1;
}

size_t kswiftk_lean_source_column(const uint8_t *bytes, size_t count, intptr_t character, uint8_t to_utf8) {
    if (!kswiftk_lean_bridge_prepare_thread()) return SIZE_MAX;
    const char *utf8 = count == 0 ? "" : (const char *)bytes;
    lean_object *text = lean_mk_string_from_bytes_unchecked(utf8, count);
    lean_object *column = lean_int64_to_int(character);
    lean_object *result = kswiftk_lean_source_compute_column(text, column, to_utf8);
    return lean_usize_of_nat_mk(result);
}

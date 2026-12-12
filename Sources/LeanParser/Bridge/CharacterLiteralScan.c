#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_char_literal_scan(size_t, size_t, size_t, size_t, size_t, lean_object *);

uint8_t kswiftk_lean_char_literal_read_byte(size_t buffer, size_t index) {
    return ((const uint8_t *)buffer)[index];
}

lean_object *kswiftk_lean_char_literal_write_word(size_t output, size_t index, uint64_t word, lean_object *world) {
    ((uint64_t *)output)[index] = word;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_char_literal_scan(const uint8_t *buffer, size_t count, size_t start,
                                                uint64_t *output, size_t capacity) {
    if (!kswiftk_lean_bridge_prepare_thread()) return 0;
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_char_literal_scan((size_t)buffer, count, start, (size_t)output, capacity, lean_io_mk_world()));
}

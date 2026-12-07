#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_deflate_huffman_decode_compute(lean_object *counts, uint64_t word,
                                                          uint8_t available, uint8_t max_length);

uint64_t kswiftk_lean_parser_deflate_huffman_decode(const intptr_t *counts, uint64_t word,
                                                   uint8_t available, uint8_t max_length) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }

    size_t count = (size_t)max_length + 1;
    lean_object *width_counts = lean_alloc_array(count, count);
    for (size_t i = 0; i < count; ++i) {
        lean_array_set_core(width_counts, i, lean_usize_to_nat((size_t)counts[i]));
    }
    return kswiftk_lean_deflate_huffman_decode_compute(width_counts, word, available, max_length);
}

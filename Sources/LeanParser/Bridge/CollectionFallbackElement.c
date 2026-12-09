#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_collection_fallback_element_compute(size_t, uint64_t, lean_object *);

uint64_t kswiftk_lean_parser_collection_fallback_element(const uint64_t *input, size_t count,
                                                        uint64_t *output, size_t capacity) {
    return kswiftk_lean_bridge_run_word_plan(input, count, output, capacity,
                                           kswiftk_lean_collection_fallback_element_compute);
}

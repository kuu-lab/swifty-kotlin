#include "../BridgeSupport.h"

extern lean_object *kswiftk_typed_compute(size_t, uint64_t, lean_object *);

uint64_t kswiftk_typed_invoke(const uint64_t *input, size_t count,
                              uint64_t *output, size_t capacity) {
    if (!input || count == 0 || (capacity && !output)) return UINT64_MAX;
    return kswiftk_lean_bridge_run_word_plan(input, count, output, capacity, kswiftk_typed_compute);
}

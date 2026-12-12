#include "../BridgeSupport.h"

extern kswiftk_lean_word_plan_compute kswiftk_typed_lookup(uint64_t key);

uint64_t kswiftk_typed_invoke(const uint64_t *input, size_t count,
                              uint64_t *output, size_t capacity) {
    if (!input || count == 0 || (capacity && !output)) return UINT64_MAX;
    kswiftk_lean_word_plan_compute compute = kswiftk_typed_lookup(input[0]);
    if (!compute) return UINT64_MAX;
    return kswiftk_lean_bridge_run_word_plan(input, count, output, capacity, compute);
}

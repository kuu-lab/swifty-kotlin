#include "../BridgeSupport.h"
#include <stdlib.h>
#include <string.h>

extern lean_object *kswiftk_lean_gc_root_liveness_compute(size_t context, size_t count, lean_object *world);

typedef struct {
    const uint64_t *input;
    uint64_t *summary;
    uint64_t *live;
} gc_root_liveness;

uint64_t kswiftk_lean_gc_root_liveness_input(size_t context, size_t index) {
    return ((gc_root_liveness *)context)->input[index];
}

lean_object *kswiftk_lean_gc_root_liveness_get(size_t context, uint8_t live, size_t index, lean_object *world) {
    (void)world;
    gc_root_liveness *state = (gc_root_liveness *)context;
    return lean_io_result_mk_ok(lean_box_uint64((live ? state->live : state->summary)[index]));
}

lean_object *kswiftk_lean_gc_root_liveness_set(size_t context, uint8_t live, size_t index, uint64_t word, lean_object *world) {
    (void)world;
    gc_root_liveness *state = (gc_root_liveness *)context;
    (live ? state->live : state->summary)[index] = word;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_gc_root_liveness(const uint64_t *input, size_t count,
                                              uint64_t *output, size_t capacity) {
    if (!input || !output || count < 2 || !input[0] || !input[1] ||
        input[0] > (count - 2) / 2 || input[1] > SIZE_MAX - 63) return UINT64_MAX;
    size_t words = (input[1] + 63) / 64;
    if (capacity > SIZE_MAX / sizeof(uint64_t) || input[0] > capacity / 2 / words ||
        capacity != 2 * input[0] * words || !kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;
    uint64_t *summary = calloc(capacity, sizeof(uint64_t));
    if (!summary) return UINT64_MAX;
    memset(output, 0, capacity * sizeof(uint64_t));
    gc_root_liveness state = { input, summary, output };
    uint64_t result = kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_gc_root_liveness_compute((size_t)&state, count, lean_io_mk_world()));
    free(summary);
    return result;
}

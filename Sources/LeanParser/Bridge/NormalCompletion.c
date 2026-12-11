#include "../BridgeSupport.h"

typedef uint8_t (*normal_completion_ask_fn)(void *, uint8_t, size_t);

typedef struct {
    void *state;
    normal_completion_ask_fn ask;
} normal_completion_input;

extern lean_object *kswiftk_lean_normal_completion_decide(
    size_t context, uint8_t shape, uint8_t inlined, size_t count, lean_object *world);

lean_object *kswiftk_lean_normal_completion_ask(
    size_t context, uint8_t query, size_t index, lean_object *world) {
    (void)world;
    const normal_completion_input *input = (const normal_completion_input *)context;
    return lean_io_result_mk_ok(lean_box(input->ask(input->state, query, index)));
}

uint64_t kswiftk_lean_parser_normal_completion(
    void *state, normal_completion_ask_fn ask, uint8_t shape, uint8_t inlined, size_t count) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;
    normal_completion_input input = { .state = state, .ask = ask };
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_normal_completion_decide((size_t)&input, shape, inlined, count, lean_io_mk_world()));
}

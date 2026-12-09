#include "../BridgeSupport.h"

typedef uint8_t (*receiver_probe_fn)(const void *, uint8_t);

typedef struct {
    const void *context;
    receiver_probe_fn probe;
} receiver_lookup;

extern lean_object *kswiftk_lean_implicit_property_receiver_select(size_t lookup, lean_object *world);

lean_object *kswiftk_lean_probe_implicit_property_receiver(size_t lookup, uint8_t candidate, lean_object *world) {
    (void)world;
    const receiver_lookup *state = (const receiver_lookup *)lookup;
    return lean_io_result_mk_ok(lean_box(state->probe(state->context, candidate)));
}

uint64_t kswiftk_lean_parser_select_implicit_property_receiver(const void *context, receiver_probe_fn probe) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    const receiver_lookup state = {.context = context, .probe = probe};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_implicit_property_receiver_select((size_t)&state, lean_io_mk_world()));
}

#include "../BridgeSupport.h"

typedef uint64_t (*method_identity_read_fn)(void *, uint8_t, uint32_t, uint32_t, size_t);

typedef struct {
    void *state;
    method_identity_read_fn read;
} method_identity_input;

extern uint8_t kswiftk_lean_method_identity_compute(size_t, uint8_t, uint32_t, uint32_t);

uint64_t kswiftk_lean_method_identity_read(size_t context, uint8_t field, uint32_t id,
                                          uint32_t peer, size_t index) {
    const method_identity_input *input = (const method_identity_input *)context;
    return input->read(input->state, field, id, peer, index);
}

uint8_t kswiftk_lean_method_identity(void *state, method_identity_read_fn read,
                                     uint32_t lhs, uint32_t rhs, uint8_t wildcards) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT8_MAX;
    method_identity_input input = {.state = state, .read = read};
    return kswiftk_lean_method_identity_compute((size_t)&input, wildcards, lhs, rhs);
}

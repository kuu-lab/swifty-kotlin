#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_local_nominal_header(size_t context, size_t count, size_t start);

uint64_t kswiftk_lean_parser_local_nominal_header(
    void *state, read_token_fn read_token, size_t count, size_t start) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {.state = state, .read_token = read_token};
    return kswiftk_lean_local_nominal_header((size_t)&callbacks, count, start);
}

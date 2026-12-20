#include "../BridgeSupport.h"

uint64_t kswiftk_lean_parser_context_parameter_function_offset(void *state, read_token_fn read_token,
                                                              size_t count) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {.state = state, .read_token = read_token};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_context_parameter_function_offset((size_t)&callbacks, count));
}

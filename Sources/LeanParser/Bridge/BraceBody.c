#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_brace_body(size_t context, size_t count, size_t start, size_t rewind,
                                            lean_object *world);
uint64_t kswiftk_lean_parser_brace_body(void *state, read_token_fn read_token,
                                        size_t count, size_t start, size_t rewind) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    parser_callbacks callbacks = {.state = state, .read_token = read_token};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_brace_body((size_t)&callbacks, count, start, rewind, lean_io_mk_world()));
}

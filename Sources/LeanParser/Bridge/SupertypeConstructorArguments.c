#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_supertype_constructor_argument_end(size_t context, size_t count,
                                                                    size_t start, lean_object *world);
uint64_t kswiftk_lean_parser_supertype_constructor_argument_end(void *state, read_token_fn read_token,
                                                                size_t count, size_t start) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    parser_callbacks callbacks = {.state = state, .read_token = read_token};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_supertype_constructor_argument_end((size_t)&callbacks, count, start, lean_io_mk_world()));
}

#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_supertype_header(size_t context, size_t count, size_t start,
                                                  size_t limit, uint8_t mode, uint8_t operation,
                                                  lean_object *world);
uint64_t kswiftk_lean_parser_scan_supertype_header(void *state, read_token_fn read_token,
                                                  size_t count, size_t start, size_t limit,
                                                  uint8_t mode, uint8_t operation) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {.state = state, .read_token = read_token};
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_supertype_header((size_t)&callbacks, count, start, limit,
                                                            mode, operation, lean_io_mk_world()));
}


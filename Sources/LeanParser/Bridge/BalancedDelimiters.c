#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_balanced_delimiter(size_t context, size_t count, size_t start,
                                                   uint8_t opening, uint8_t closing, lean_object *world);
uint64_t kswiftk_lean_parser_scan_balanced_delimiter(void *state, read_token_fn read_token,
                                                    size_t count, size_t start,
                                                    uint8_t opening, uint8_t closing) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {.state = state, .read_token = read_token};
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_balanced_delimiter((size_t)&callbacks, count, start,
                                                             opening, closing, lean_io_mk_world()));
}


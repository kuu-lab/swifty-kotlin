#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_local_function_header_tail(size_t context, size_t count, size_t start,
                                                          uint8_t allows_where_clause, lean_object *world);

lean_object *kswiftk_lean_write_local_function_return_type_end(size_t context, size_t end, lean_object *world) {
    (void)world;
    parser_callbacks *callbacks = (parser_callbacks *)context;
    size_t *return_type_end = callbacks->feature;
    *return_type_end = end;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_local_function_header_tail(void *state, read_token_fn read_token, size_t count,
                                                        size_t start, uint8_t allows_where_clause,
                                                        size_t *return_type_end) {
    if (start > count || !kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {.state = state, .read_token = read_token, .feature = return_type_end};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_local_function_header_tail((size_t)&callbacks, count, start, allows_where_clause, lean_io_mk_world()));
}

#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_local_declaration_tail(size_t context, size_t count, lean_object *world);

lean_object *kswiftk_lean_write_local_declaration_tail(size_t context, size_t annotation_start,
                                                     size_t annotation_end, size_t diagnostic_index,
                                                     size_t initializer_marker, lean_object *world) {
    (void)world;
    parser_callbacks *callbacks = (parser_callbacks *)context;
    size_t *indices = callbacks->feature;
    indices[0] = annotation_start;
    indices[1] = annotation_end;
    indices[2] = diagnostic_index;
    indices[3] = initializer_marker;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_local_declaration_tail(void *state, read_token_fn read_token, size_t count,
                                                   size_t *indices) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {.state = state, .read_token = read_token, .feature = indices};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_local_declaration_tail((size_t)&callbacks, count, lean_io_mk_world()));
}

#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_inline_expr_alias_resolution_compute(
    size_t context, uint64_t input_count, lean_object *world);

uint64_t kswiftk_lean_inline_expr_alias_resolution_read(size_t context, uint64_t index) {
    return ((const uint64_t *)context)[index];
}

uint64_t kswiftk_lean_parser_inline_expr_alias_resolve(const uint64_t *input, size_t input_count) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_inline_expr_alias_resolution_compute((size_t)input, input_count, lean_io_mk_world()));
}

#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_unsafe_variance_collect(size_t context, uint32_t root, lean_object *world);

typedef uint64_t (*unsafe_variance_exchange_fn)(void *, uint8_t, uint64_t);

typedef struct {
    void *swift_context;
    unsafe_variance_exchange_fn exchange;
} unsafe_variance_source;

lean_object *kswiftk_lean_unsafe_variance_exchange(size_t context, uint8_t request, uint64_t word, lean_object *world) {
    (void)world;
    unsafe_variance_source *source = (unsafe_variance_source *)context;
    return lean_io_result_mk_ok(lean_box_uint64(source->exchange(source->swift_context, request, word)));
}

uint64_t kswiftk_lean_parser_unsafe_variance_symbols(
    uint32_t root, void *swift_context, unsafe_variance_exchange_fn exchange) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    unsafe_variance_source source = {swift_context, exchange};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_unsafe_variance_collect((size_t)&source, root, lean_io_mk_world()));
}

#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_imported_object_dispatch_resolve(
    size_t context, uint64_t name, size_t import_count, size_t candidate_count, lean_object *world);

typedef uint64_t (*imported_object_dispatch_query_fn)(void *, uint8_t, uint64_t, uint64_t);

typedef struct {
    const uint64_t *words;
    void *swift_context;
    imported_object_dispatch_query_fn query;
} imported_object_dispatch_io;

uint64_t kswiftk_lean_imported_object_dispatch_read_word(size_t context, size_t index) {
    return ((const imported_object_dispatch_io *)context)->words[index];
}

lean_object *kswiftk_lean_imported_object_dispatch_query(
    size_t context, uint8_t operation, uint64_t first, uint64_t second, lean_object *world) {
    (void)world;
    const imported_object_dispatch_io *io = (const imported_object_dispatch_io *)context;
    return lean_io_result_mk_ok(lean_box_uint64(io->query(io->swift_context, operation, first, second)));
}

uint64_t kswiftk_lean_parser_imported_object_dispatch_receivers(
    const uint64_t *words, uint64_t name, size_t import_count, size_t candidate_count,
    void *swift_context, imported_object_dispatch_query_fn query) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    imported_object_dispatch_io io = {words, swift_context, query};
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_imported_object_dispatch_resolve(
        (size_t)&io, name, import_count, candidate_count, lean_io_mk_world()));
}

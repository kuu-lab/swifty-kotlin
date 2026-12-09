#include "../BridgeSupport.h"
#include <string.h>

extern lean_object *kswiftk_lean_imported_method_resolve(
    size_t context, size_t count, uint64_t arity, uint8_t is_suspend, lean_object *world);

typedef struct {
    const uint64_t *words;
    void *swift_context;
    const uint8_t *(*read_signature)(void *, uint8_t, size_t, size_t *);
    uint64_t (*load_shape)(void *, size_t);
} imported_method_io;

uint64_t kswiftk_lean_imported_method_read_word(size_t context, size_t index) {
    return ((const imported_method_io *)context)->words[index];
}

lean_object *kswiftk_lean_imported_method_read_signature(
    size_t context, uint8_t source, size_t index, lean_object *world) {
    (void)world;
    const imported_method_io *io = (const imported_method_io *)context;
    size_t count = 0;
    const uint8_t *bytes = io->read_signature(io->swift_context, source, index, &count);
    lean_object *result = lean_alloc_sarray(1, count, count);
    if (count != 0) {
        memcpy(lean_sarray_cptr(result), bytes, count);
    }
    return lean_io_result_mk_ok(result);
}

lean_object *kswiftk_lean_imported_method_load_shape(size_t context, size_t index, lean_object *world) {
    (void)world;
    const imported_method_io *io = (const imported_method_io *)context;
    return lean_io_result_mk_ok(lean_box_uint64(io->load_shape(io->swift_context, index)));
}

uint64_t kswiftk_lean_parser_resolve_imported_method(
    const uint64_t *words, size_t count, uint64_t arity, uint8_t is_suspend,
    void *swift_context, const uint8_t *(*read_signature)(void *, uint8_t, size_t, size_t *),
    uint64_t (*load_shape)(void *, size_t)) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    imported_method_io io = {words, swift_context, read_signature, load_shape};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_imported_method_resolve((size_t)&io, count, arity, is_suspend, lean_io_mk_world()));
}

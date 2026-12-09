#include "../BridgeSupport.h"

typedef uint8_t (*klib_signature_read_fn)(void *, uint64_t, uint64_t, uint64_t *, uint64_t *);
typedef uint8_t (*klib_signature_assemble_fn)(void *, uint64_t);

typedef struct {
    void *state;
    klib_signature_read_fn read;
    klib_signature_assemble_fn assemble;
} klib_signature_callbacks;

extern lean_object *kswiftk_lean_klib_public_signature_resolve(size_t context, uint64_t index, lean_object *world);

lean_object *kswiftk_lean_klib_public_signature_read(size_t context, uint64_t frame, uint64_t index,
                                                    lean_object *world) {
    (void)world;
    klib_signature_callbacks *callbacks = (klib_signature_callbacks *)context;
    uint64_t first = 0, second = 0;
    uint8_t tag = callbacks->read(callbacks->state, frame, index, &first, &second);
    lean_object *children = lean_alloc_ctor(0, 2, 0);
    lean_ctor_set(children, 0, lean_box_uint64(first));
    lean_ctor_set(children, 1, lean_box_uint64(second));
    lean_object *result = lean_alloc_ctor(0, 2, 0);
    lean_ctor_set(result, 0, lean_box(tag));
    lean_ctor_set(result, 1, children);
    return lean_io_result_mk_ok(result);
}

lean_object *kswiftk_lean_klib_public_signature_assemble(size_t context, uint64_t frame, lean_object *world) {
    (void)world;
    klib_signature_callbacks *callbacks = (klib_signature_callbacks *)context;
    return lean_io_result_mk_ok(lean_box(callbacks->assemble(callbacks->state, frame)));
}

uint64_t kswiftk_lean_parser_klib_public_signature(
    void *state, klib_signature_read_fn read, klib_signature_assemble_fn assemble, uint64_t index) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    klib_signature_callbacks callbacks = {.state = state, .read = read, .assemble = assemble};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_klib_public_signature_resolve((size_t)&callbacks, index, lean_io_mk_world()));
}

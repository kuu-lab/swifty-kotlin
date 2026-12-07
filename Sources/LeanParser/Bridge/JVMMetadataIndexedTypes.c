#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_jvm_metadata_type_expand(size_t context, uint64_t root,
                                                         size_t table_size, size_t first_nullable,
                                                         lean_object *world);

typedef struct {
    void *state;
    /* The load header packs the child count above the nullable bit; UINT64_MAX signals failure. */
    uint64_t (*load)(void *, uint64_t);
    uint64_t (*child)(void *, size_t);
    uint8_t (*finish)(void *, uint64_t, uint8_t);
} metadata_type_callbacks;

lean_object *kswiftk_lean_jvm_metadata_type_load(size_t context, uint64_t reference, lean_object *world) {
    (void)world;
    metadata_type_callbacks *callbacks = (metadata_type_callbacks *)context;
    return lean_io_result_mk_ok(lean_box_uint64(callbacks->load(callbacks->state, reference)));
}

lean_object *kswiftk_lean_jvm_metadata_type_child(size_t context, size_t index, lean_object *world) {
    (void)world;
    metadata_type_callbacks *callbacks = (metadata_type_callbacks *)context;
    return lean_io_result_mk_ok(lean_box_uint64(callbacks->child(callbacks->state, index)));
}

lean_object *kswiftk_lean_jvm_metadata_type_finish(size_t context, uint64_t reference, uint8_t nullable, lean_object *world) {
    (void)world;
    metadata_type_callbacks *callbacks = (metadata_type_callbacks *)context;
    return lean_io_result_mk_ok(lean_box(callbacks->finish(callbacks->state, reference, nullable)));
}

int32_t kswiftk_lean_parser_expand_jvm_metadata_type(
    uint64_t root, size_t table_size, size_t first_nullable, void *state,
    uint64_t (*load)(void *, uint64_t), uint64_t (*child)(void *, size_t),
    uint8_t (*finish)(void *, uint64_t, uint8_t)
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    metadata_type_callbacks callbacks = {state, load, child, finish};
    lean_object *result = kswiftk_lean_jvm_metadata_type_expand((size_t)&callbacks, root, table_size,
                                                               first_nullable, lean_io_mk_world());
    bool expanded = lean_io_result_is_ok(result) && lean_unbox(lean_io_result_get_value(result));
    lean_dec_ref(result);
    return expanded;
}

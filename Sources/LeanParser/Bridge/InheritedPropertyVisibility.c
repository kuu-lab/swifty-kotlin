#include "../BridgeSupport.h"

typedef uint64_t (*read_property_fact)(void *, uint32_t, uint8_t);
typedef size_t (*load_property_ids)(void *, uint32_t, uint8_t);
typedef uint32_t (*read_property_id)(void *, size_t);

typedef struct {
    void *context;
    read_property_fact read_fact;
    load_property_ids load_ids;
    read_property_id read_id;
} property_visibility_context;

extern lean_object *kswiftk_lean_inherited_property_compute(size_t, uint32_t, lean_object *);

lean_object *kswiftk_lean_inherited_property_read_fact(size_t context, uint32_t node,
                                                       uint8_t field, lean_object *world) {
    (void)world;
    property_visibility_context *lookup = (property_visibility_context *)context;
    return lean_io_result_mk_ok(lean_box_uint64(lookup->read_fact(lookup->context, node, field)));
}

lean_object *kswiftk_lean_inherited_property_read_ids(size_t context, uint32_t node,
                                                      uint8_t children, lean_object *world) {
    (void)world;
    property_visibility_context *lookup = (property_visibility_context *)context;
    size_t count = lookup->load_ids(lookup->context, node, children);
    lean_object *ids = lean_mk_empty_array_with_capacity(lean_usize_to_nat(count));
    for (size_t i = 0; i < count; ++i) {
        ids = lean_array_push(ids, lean_box_uint32(lookup->read_id(lookup->context, i)));
    }
    return lean_io_result_mk_ok(ids);
}

uint64_t kswiftk_lean_parser_inherited_property_visibility(
    void *context, read_property_fact read_fact, load_property_ids load_ids,
    read_property_id read_id, uint32_t property
) {
    if (!read_fact || !load_ids || !read_id || !kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    property_visibility_context lookup = {context, read_fact, load_ids, read_id};
    lean_object *result = kswiftk_lean_inherited_property_compute((size_t)&lookup, property, lean_io_mk_world());
    return kswiftk_lean_bridge_unpack_uint64(result);
}

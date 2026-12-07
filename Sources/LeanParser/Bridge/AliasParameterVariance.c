#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_alias_parameter_variance_compute(
    size_t context, uint32_t root, uint32_t parameter, uint64_t max_depth, lean_object *world);

typedef struct {
    void *swift_context;
    uint64_t (*load)(void *context, uint32_t type);
    uint64_t (*read_child)(void *context, size_t index);
} alias_parameter_source;

lean_object *kswiftk_lean_alias_parameter_load(size_t context, uint32_t type, lean_object *world) {
    (void)world;
    alias_parameter_source *source = (alias_parameter_source *)context;
    return lean_io_result_mk_ok(lean_box_uint64(source->load(source->swift_context, type)));
}

lean_object *kswiftk_lean_alias_parameter_read_child(size_t context, size_t index, lean_object *world) {
    (void)world;
    alias_parameter_source *source = (alias_parameter_source *)context;
    return lean_io_result_mk_ok(lean_box_uint64(source->read_child(source->swift_context, index)));
}

uint64_t kswiftk_lean_parser_alias_parameter_variance(
    uint32_t root, uint32_t parameter, uint64_t max_depth, void *swift_context,
    uint64_t (*load)(void *, uint32_t), uint64_t (*read_child)(void *, size_t)) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    alias_parameter_source source = {swift_context, load, read_child};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_alias_parameter_variance_compute((size_t)&source, root, parameter, max_depth, lean_io_mk_world()));
}

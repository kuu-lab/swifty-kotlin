#include "../BridgeSupport.h"

typedef size_t (*load_component_fallback_fn)(void *);
typedef uint64_t (*read_component_candidate_fn)(void *, size_t);

typedef struct {
    void *state;
    load_component_fallback_fn load_fallback;
    read_component_candidate_fn read;
} component_extension_callbacks;

extern lean_object *kswiftk_lean_component_extension_compute(size_t context, size_t scoped_count,
                                                            lean_object *world);

lean_object *kswiftk_lean_component_extension_load_fallback(size_t context, lean_object *world) {
    (void)world;
    component_extension_callbacks *callbacks = (component_extension_callbacks *)context;
    return lean_io_result_mk_ok(lean_box_usize(callbacks->load_fallback(callbacks->state)));
}

lean_object *kswiftk_lean_component_extension_read(size_t context, size_t index, lean_object *world) {
    (void)world;
    component_extension_callbacks *callbacks = (component_extension_callbacks *)context;
    return lean_io_result_mk_ok(lean_box_uint64(callbacks->read(callbacks->state, index)));
}

uint64_t kswiftk_lean_parser_select_component_extension(void *state, size_t scoped_count,
                                                        load_component_fallback_fn load_fallback,
                                                        read_component_candidate_fn read) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    component_extension_callbacks callbacks = {
        .state = state, .load_fallback = load_fallback, .read = read
    };
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_component_extension_compute((size_t)&callbacks, scoped_count, lean_io_mk_world())
    );
}

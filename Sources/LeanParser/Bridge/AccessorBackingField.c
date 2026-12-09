#include "../BridgeSupport.h"

typedef uint8_t (*accessor_inspect_fn)(void *, uint32_t);
typedef uint8_t (*accessor_bind_fn)(void *, uint32_t);
typedef uint64_t (*accessor_read_fn)(void *, uint8_t, size_t, size_t);

typedef struct {
    void *state;
    accessor_inspect_fn inspect;
    accessor_bind_fn bind;
    accessor_read_fn read;
} accessor_callbacks;

extern lean_object *kswiftk_lean_scan_accessor_backing_field(size_t context, lean_object *world);

lean_object *kswiftk_lean_accessor_inspect(size_t context, uint32_t id, lean_object *world) {
    (void)world;
    accessor_callbacks *callbacks = (accessor_callbacks *)context;
    return lean_io_result_mk_ok(lean_box(callbacks->inspect(callbacks->state, id)));
}

lean_object *kswiftk_lean_accessor_bind(size_t context, uint32_t id, lean_object *world) {
    (void)world;
    accessor_callbacks *callbacks = (accessor_callbacks *)context;
    return lean_io_result_mk_ok(lean_box(callbacks->bind(callbacks->state, id)));
}

lean_object *kswiftk_lean_accessor_read(size_t context, uint8_t slot, size_t branch, size_t index,
                                        lean_object *world) {
    (void)world;
    accessor_callbacks *callbacks = (accessor_callbacks *)context;
    return lean_io_result_mk_ok(lean_box_uint64(callbacks->read(callbacks->state, slot, branch, index)));
}

uint64_t kswiftk_lean_parser_scan_accessor_backing_field(void *state, accessor_inspect_fn inspect,
                                                         accessor_bind_fn bind, accessor_read_fn read) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    accessor_callbacks callbacks = {.state = state, .inspect = inspect, .bind = bind, .read = read};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_scan_accessor_backing_field((size_t)&callbacks, lean_io_mk_world()));
}

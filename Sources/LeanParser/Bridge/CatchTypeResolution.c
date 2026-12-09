#include "../BridgeSupport.h"

typedef uint8_t (*catch_type_lookup_fn)(const void *, uint8_t, size_t);

typedef struct {
    const void *state;
    catch_type_lookup_fn lookup;
} catch_type_callbacks;

extern lean_object *kswiftk_lean_catch_type_resolution_compute(size_t context, size_t path_length,
                                                               uint8_t has_type, uint8_t type_resolved,
                                                               lean_object *world);

lean_object *kswiftk_lean_catch_type_lookup(size_t context, uint8_t operation, size_t index, lean_object *world) {
    (void)world;
    const catch_type_callbacks *callbacks = (const catch_type_callbacks *)context;
    return lean_io_result_mk_ok(lean_box(callbacks->lookup(callbacks->state, operation, index)));
}

uint64_t kswiftk_lean_parser_catch_type_resolution(const void *state, catch_type_lookup_fn lookup,
                                                size_t path_length, uint8_t has_type, uint8_t type_resolved) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    catch_type_callbacks callbacks = {.state = state, .lookup = lookup};
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_catch_type_resolution_compute(
        (size_t)&callbacks, path_length, has_type, type_resolved, lean_io_mk_world()));
}

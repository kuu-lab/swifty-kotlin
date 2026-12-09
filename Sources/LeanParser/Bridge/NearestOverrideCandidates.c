#include "../BridgeSupport.h"

typedef size_t (*load_override_members)(void *, uint32_t, uint8_t);
typedef uint32_t (*read_override_member)(void *, size_t);
typedef void (*emit_override_candidate)(void *, uint32_t);

typedef struct {
    void *swift_context;
    load_override_members load;
    read_override_member read;
} nearest_override_io;

extern lean_object *kswiftk_lean_nearest_override_compute(size_t context, uint32_t owner,
                                                        lean_object *world);

lean_object *kswiftk_lean_nearest_override_read_members(size_t context, uint32_t owner,
                                                       uint8_t want_matches, lean_object *world) {
    (void)world;
    nearest_override_io *io = (nearest_override_io *)context;
    size_t count = io->load(io->swift_context, owner, want_matches);
    lean_object *members = lean_mk_empty_array_with_capacity(lean_usize_to_nat(count));
    for (size_t index = 0; index < count; ++index) {
        members = lean_array_push(members, lean_box_uint32(io->read(io->swift_context, index)));
    }
    return lean_io_result_mk_ok(members);
}

int32_t kswiftk_lean_parser_nearest_override_candidates(uint32_t owner, void *swift_context,
                                                      load_override_members load,
                                                      read_override_member read,
                                                      emit_override_candidate emit) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    nearest_override_io io = {.swift_context = swift_context, .load = load, .read = read};
    lean_object *result = kswiftk_lean_nearest_override_compute((size_t)&io, owner, lean_io_mk_world());
    bool ok = lean_io_result_is_ok(result);
    if (ok) {
        lean_object *candidates = lean_io_result_get_value(result);
        for (size_t index = 0; index < lean_array_size(candidates); ++index) {
            emit(swift_context, lean_unbox_uint32(lean_array_get_core(candidates, index)));
        }
    }
    lean_dec_ref(result);
    return ok;
}

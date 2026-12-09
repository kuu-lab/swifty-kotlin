#include "../BridgeSupport.h"

typedef uint64_t (*read_parent)(void *, uint32_t, uint64_t);

/* Fields: 0 packs the name above function/operator bits, 1 reads arity, 2 reads owner. */
typedef uint64_t (*read_candidate)(void *, uint32_t, uint32_t, uint64_t, uint8_t);

typedef struct {
    void *state;
    read_parent parent;
    read_candidate candidate;
} object_literal_operator_lookup;

extern lean_object *kswiftk_lean_object_literal_inherits_operator(
    size_t context, uint32_t owner, uint32_t name, uint64_t arity, lean_object *world);

lean_object *kswiftk_lean_object_literal_operator_parent(
    size_t context, uint32_t owner, uint64_t index, lean_object *world) {
    const object_literal_operator_lookup *lookup = (const object_literal_operator_lookup *)context;
    return lean_io_result_mk_ok(lean_box_uint64(lookup->parent(lookup->state, owner, index)));
}

lean_object *kswiftk_lean_object_literal_operator_candidate(
    size_t context, uint32_t owner, uint32_t name, uint64_t index, uint8_t field, lean_object *world) {
    const object_literal_operator_lookup *lookup = (const object_literal_operator_lookup *)context;
    return lean_io_result_mk_ok(lean_box_uint64(lookup->candidate(lookup->state, owner, name, index, field)));
}

uint64_t kswiftk_lean_parser_object_literal_inherits_operator(
    void *state, read_parent parent, read_candidate candidate,
    uint32_t owner, uint32_t name, uint64_t arity) {
    if (!state || !parent || !candidate || !kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;
    object_literal_operator_lookup lookup = {state, parent, candidate};
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_object_literal_inherits_operator(
        (size_t)&lookup, owner, name, arity, lean_io_mk_world()));
}

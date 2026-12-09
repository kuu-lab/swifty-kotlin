#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_callable_reference_target_compute(
    size_t context, size_t count, lean_object *world);

typedef struct {
    const uint32_t *candidates;
    const void *swift_context;
    uint8_t (*expected_context)(const void *);
    uint8_t (*probe_binding)(const void *, uint8_t, uint32_t);
    uint8_t (*allows_unmatched)(const void *, uint32_t);
} callable_reference_io;

uint32_t kswiftk_lean_callable_reference_read_candidate(size_t context, size_t index) {
    const callable_reference_io *io = (const callable_reference_io *)context;
    return io->candidates[index];
}

lean_object *kswiftk_lean_callable_reference_expected_context(size_t context, lean_object *world) {
    (void)world;
    const callable_reference_io *io = (const callable_reference_io *)context;
    return lean_io_result_mk_ok(lean_box(io->expected_context(io->swift_context)));
}

lean_object *kswiftk_lean_callable_reference_probe_binding(
    size_t context, uint8_t probe, uint32_t candidate, lean_object *world
) {
    (void)world;
    const callable_reference_io *io = (const callable_reference_io *)context;
    return lean_io_result_mk_ok(lean_box(io->probe_binding(io->swift_context, probe, candidate)));
}

lean_object *kswiftk_lean_callable_reference_allows_unmatched(
    size_t context, uint32_t candidate, lean_object *world
) {
    (void)world;
    const callable_reference_io *io = (const callable_reference_io *)context;
    return lean_io_result_mk_ok(lean_box(io->allows_unmatched(io->swift_context, candidate)));
}

uint64_t kswiftk_lean_parser_choose_callable_reference_target(
    const uint32_t *candidates, size_t count, const void *swift_context,
    uint8_t (*expected_context)(const void *),
    uint8_t (*probe_binding)(const void *, uint8_t, uint32_t),
    uint8_t (*allows_unmatched)(const void *, uint32_t)
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    const callable_reference_io io = {
        .candidates = candidates,
        .swift_context = swift_context,
        .expected_context = expected_context,
        .probe_binding = probe_binding,
        .allows_unmatched = allows_unmatched,
    };
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_callable_reference_target_compute(
        (size_t)&io, count, lean_io_mk_world()));
}

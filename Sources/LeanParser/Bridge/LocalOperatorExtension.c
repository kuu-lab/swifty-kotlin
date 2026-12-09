#include "../BridgeSupport.h"

typedef uint8_t (*local_operator_extension_query_fn)(const void *, size_t, size_t);

typedef struct {
    const void *state;
    local_operator_extension_query_fn query;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} local_operator_extension_io;

extern lean_object *kswiftk_lean_local_operator_extension_compute(
    size_t context, size_t candidate_count, uint8_t receiver_is_error, uint8_t has_call, lean_object *world
);

uint8_t kswiftk_lean_local_operator_extension_query(size_t context, size_t candidate, size_t fact) {
    const local_operator_extension_io *io = (const local_operator_extension_io *)context;
    return io->query(io->state, candidate, fact);
}

lean_object *kswiftk_lean_local_operator_extension_write(size_t context, uint64_t value, lean_object *world) {
    (void)world;
    local_operator_extension_io *io = (local_operator_extension_io *)context;
    if (io->written >= io->capacity) {
        io->invalid = 1;
    } else {
        io->output[io->written++] = value;
    }
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_local_operator_extension(
    uint8_t receiver_is_error, uint8_t has_call, size_t candidate_count,
    const void *state, local_operator_extension_query_fn query,
    uint64_t *output, size_t capacity
) {
    if (!kswiftk_lean_bridge_prepare_thread() || (capacity != 0 && output == NULL)) {
        return UINT64_MAX;
    }
    local_operator_extension_io io = {
        .state = state, .query = query, .output = output,
        .capacity = capacity, .written = 0, .invalid = 0
    };
    lean_object *result = kswiftk_lean_local_operator_extension_compute(
        (size_t)&io, candidate_count, receiver_is_error, has_call, lean_io_mk_world()
    );
    uint64_t count = kswiftk_lean_bridge_unpack_uint64(result);
    return io.invalid || io.written != count ? UINT64_MAX : count;
}

#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_anonymous_function_start_compute(size_t context, uint64_t input_count, lean_object *world);

typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} anonymous_function_start_io;

uint64_t kswiftk_lean_anonymous_function_start_read(size_t context, uint64_t index) {
    anonymous_function_start_io *io = (anonymous_function_start_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return UINT64_MAX;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_anonymous_function_start_write(size_t context, uint64_t value, lean_object *world) {
    (void)world;
    anonymous_function_start_io *io = (anonymous_function_start_io *)context;
    if (io->written >= io->capacity) {
        io->invalid = 1;
    } else {
        io->output[io->written++] = value;
    }
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_anonymous_function_start(const uint64_t *input, size_t input_count,
                                                      uint64_t *output, size_t capacity) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    anonymous_function_start_io io = {.input = input, .input_count = input_count, .output = output,
                                      .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_anonymous_function_start_compute((size_t)&io, input_count, lean_io_mk_world());
    uint64_t count = kswiftk_lean_bridge_unpack_uint64(result);
    return io.invalid || io.written != count ? UINT64_MAX : count;
}

extern lean_object *kswiftk_lean_context_parameter_function_offset(size_t context, size_t count,
                                                                 lean_object *world);

uint64_t kswiftk_lean_parser_context_parameter_function_offset(void *state, read_token_fn read_token,
                                                              size_t count) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    parser_callbacks callbacks = {.state = state, .read_token = read_token};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_context_parameter_function_offset((size_t)&callbacks, count, lean_io_mk_world()));
}

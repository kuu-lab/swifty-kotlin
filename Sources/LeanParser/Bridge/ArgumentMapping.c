#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_argument_mapping_compute(size_t context, uint64_t input_count, lean_object *world);
extern lean_object *kswiftk_lean_callable_value_order_compute(size_t context, uint64_t input_count, lean_object *world);

typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} argument_mapping_io;

uint64_t kswiftk_lean_argument_mapping_read(size_t context, uint64_t index) {
    argument_mapping_io *io = (argument_mapping_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return UINT64_MAX;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_argument_mapping_write(size_t context, uint64_t value, lean_object *world) {
    (void)world;
    argument_mapping_io *io = (argument_mapping_io *)context;
    if (io->written >= io->capacity) {
        io->invalid = 1;
    } else {
        io->output[io->written++] = value;
    }
    return lean_io_result_mk_ok(lean_box(0));
}

static uint64_t run_argument_mapping(const uint64_t *input, size_t input_count, uint64_t *output,
                                     size_t capacity, kswiftk_lean_word_plan_compute compute) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    argument_mapping_io io = {.input = input, .input_count = input_count, .output = output,
                          .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = compute((size_t)&io, input_count, lean_io_mk_world());
    uint64_t count = kswiftk_lean_bridge_unpack_uint64(result);
    return io.invalid || io.written != count ? UINT64_MAX : count;
}

uint64_t kswiftk_lean_parser_argument_mapping(const uint64_t *input, size_t input_count,
                                             uint64_t *output, size_t capacity) {
    return run_argument_mapping(input, input_count, output, capacity, kswiftk_lean_argument_mapping_compute);
}

uint64_t kswiftk_lean_parser_callable_value_order(const uint64_t *input, size_t input_count,
                                                 uint64_t *output, size_t capacity) {
    return run_argument_mapping(input, input_count, output, capacity, kswiftk_lean_callable_value_order_compute);
}

#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_when_branch_body_end_compute(size_t context, uint64_t input_count, lean_object *world);
extern lean_object *kswiftk_lean_when_branch_body_consumed_count_compute(size_t context, uint64_t input_count,
                                                                       lean_object *world);

typedef lean_object *(*when_branch_body_scan)(size_t, uint64_t, lean_object *);

typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} when_branch_body_end_io;

uint64_t kswiftk_lean_when_branch_body_end_read(size_t context, uint64_t index) {
    when_branch_body_end_io *io = (when_branch_body_end_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return UINT64_MAX;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_when_branch_body_end_write(size_t context, uint64_t value, lean_object *world) {
    (void)world;
    when_branch_body_end_io *io = (when_branch_body_end_io *)context;
    if (io->written >= io->capacity) {
        io->invalid = 1;
    } else {
        io->output[io->written++] = value;
    }
    return lean_io_result_mk_ok(lean_box(0));
}

static uint64_t run_when_branch_body_scan(when_branch_body_scan scan, const uint64_t *input,
                                          size_t input_count, uint64_t *output, size_t capacity) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    when_branch_body_end_io io = {.input = input, .input_count = input_count, .output = output,
                                  .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = scan((size_t)&io, input_count, lean_io_mk_world());
    uint64_t count = kswiftk_lean_bridge_unpack_uint64(result);
    return io.invalid || io.written != count ? UINT64_MAX : count;
}

uint64_t kswiftk_lean_parser_when_branch_body_end(const uint64_t *input, size_t input_count,
                                                  uint64_t *output, size_t capacity) {
    return run_when_branch_body_scan(kswiftk_lean_when_branch_body_end_compute, input, input_count, output, capacity);
}

uint64_t kswiftk_lean_parser_when_branch_body_consumed_count(const uint64_t *input, size_t input_count,
                                                            uint64_t *output, size_t capacity) {
    return run_when_branch_body_scan(kswiftk_lean_when_branch_body_consumed_count_compute,
                                     input, input_count, output, capacity);
}

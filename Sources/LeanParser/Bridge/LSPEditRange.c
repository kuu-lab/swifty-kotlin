#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_lsp_override_insertion_compute(size_t context, uint64_t input_count, lean_object *world);
extern lean_object *kswiftk_lean_lsp_const_removal_compute(size_t context, uint64_t input_count, lean_object *world);

typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} lsp_edit_range_io;

uint64_t kswiftk_lean_lsp_edit_range_read(size_t context, uint64_t index) {
    lsp_edit_range_io *io = (lsp_edit_range_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return UINT64_MAX;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_lsp_edit_range_write(size_t context, uint64_t value, lean_object *world) {
    (void)world;
    lsp_edit_range_io *io = (lsp_edit_range_io *)context;
    if (io->written >= io->capacity) {
        io->invalid = 1;
    } else {
        io->output[io->written++] = value;
    }
    return lean_io_result_mk_ok(lean_box(0));
}

static uint64_t lsp_edit_range_run(lean_object *(*compute)(size_t, uint64_t, lean_object *),
                                   const uint64_t *input, size_t input_count,
                                   uint64_t *output, size_t capacity) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    lsp_edit_range_io io = {.input = input, .input_count = input_count, .output = output,
                          .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = compute((size_t)&io, input_count, lean_io_mk_world());
    uint64_t count = kswiftk_lean_bridge_unpack_uint64(result);
    return io.invalid || io.written != count ? UINT64_MAX : count;
}

uint64_t kswiftk_lean_parser_lsp_override_insertion(const uint64_t *input, size_t input_count,
                                                    uint64_t *output, size_t capacity) {
    return lsp_edit_range_run(kswiftk_lean_lsp_override_insertion_compute, input, input_count, output, capacity);
}

uint64_t kswiftk_lean_parser_lsp_const_removal(const uint64_t *input, size_t input_count,
                                               uint64_t *output, size_t capacity) {
    return lsp_edit_range_run(kswiftk_lean_lsp_const_removal_compute, input, input_count, output, capacity);
}

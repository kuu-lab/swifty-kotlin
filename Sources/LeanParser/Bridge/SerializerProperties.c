#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_serializer_properties_compute(size_t context, uint64_t input_count, lean_object *world);

typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} serializer_properties_io;

uint64_t kswiftk_lean_serializer_properties_read(size_t context, uint64_t index) {
    serializer_properties_io *io = (serializer_properties_io *)context;
    if (index >= io->input_count) {
        io->invalid = 1;
        return UINT64_MAX;
    }
    return io->input[index];
}

lean_object *kswiftk_lean_serializer_properties_write(size_t context, uint64_t value, lean_object *world) {
    (void)world;
    serializer_properties_io *io = (serializer_properties_io *)context;
    if (io->written >= io->capacity) {
        io->invalid = 1;
    } else {
        io->output[io->written++] = value;
    }
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_serializer_properties(const uint64_t *input, size_t input_count,
                                                   uint64_t *output, size_t capacity) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    serializer_properties_io io = {.input = input, .input_count = input_count, .output = output,
                                   .capacity = capacity, .written = 0, .invalid = 0};
    lean_object *result = kswiftk_lean_serializer_properties_compute((size_t)&io, input_count, lean_io_mk_world());
    uint64_t count = kswiftk_lean_bridge_unpack_uint64(result);
    return io.invalid || io.written != count ? UINT64_MAX : count;
}

#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_test_suite_hooks_compute(size_t context, size_t count, uint8_t has_suite,
                                                         lean_object *world);

typedef uint8_t (*compare_hook_names_fn)(const void *, size_t, size_t);

typedef struct {
    const uint8_t *flags;
    const void *names;
    compare_hook_names_fn name_lt;
    uint64_t *output;
    size_t capacity;
    size_t written;
    bool overflow;
} suite_hooks_io;

uint8_t kswiftk_lean_test_suite_hook_flags(size_t context, size_t index) {
    const suite_hooks_io *io = (const suite_hooks_io *)context;
    return io->flags[index];
}

uint8_t kswiftk_lean_test_suite_hook_name_lt(size_t context, size_t lhs, size_t rhs) {
    const suite_hooks_io *io = (const suite_hooks_io *)context;
    return io->name_lt(io->names, lhs, rhs);
}

lean_object *kswiftk_lean_test_suite_hook_write(size_t context, uint64_t value, lean_object *world) {
    (void)world;
    suite_hooks_io *io = (suite_hooks_io *)context;
    if (io->written < io->capacity) {
        io->output[io->written++] = value;
    } else {
        io->overflow = true;
    }
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_test_suite_hooks(const uint8_t *flags, size_t count, uint8_t has_suite,
                                              const void *names, compare_hook_names_fn name_lt,
                                              uint64_t *output, size_t capacity) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    suite_hooks_io io = {.flags = flags, .names = names, .name_lt = name_lt, .output = output, .capacity = capacity};
    lean_object *result = kswiftk_lean_test_suite_hooks_compute((size_t)&io, count, has_suite, lean_io_mk_world());
    uint64_t written = kswiftk_lean_bridge_unpack_uint64(result);
    return io.overflow || io.written != written ? UINT64_MAX : written;
}

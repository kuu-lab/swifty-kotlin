#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_klib_backref_copy_compute(
    size_t context, uint64_t output_count, uint64_t length, uint64_t distance,
    uint64_t remaining, lean_object *world);

typedef struct {
    const uint8_t *bytes;
    size_t count;
    uint64_t *output;
    size_t capacity;
    size_t written;
    int invalid;
} klib_backref_io;

uint8_t kswiftk_lean_klib_backref_read_byte(size_t context, uint64_t offset) {
    klib_backref_io *io = (klib_backref_io *)context;
    if (offset >= io->count || io->bytes == NULL) {
        io->invalid = 1;
        return 0;
    }
    return io->bytes[offset];
}

lean_object *kswiftk_lean_klib_backref_write_output(size_t context, uint64_t index, uint64_t value,
                                                    lean_object *world) {
    (void)world;
    klib_backref_io *io = (klib_backref_io *)context;
    if (index >= io->capacity) {
        io->invalid = 1;
    } else {
        io->output[index] = value;
    }
    io->written += 1;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_klib_backref_copy(
    const uint8_t *bytes, size_t count, uint64_t length, uint64_t distance,
    uint64_t remaining, uint64_t *output, size_t capacity) {
    if ((count > 0 && bytes == NULL) || output == NULL || !kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    klib_backref_io io = {
        .bytes = bytes,
        .count = count,
        .output = output,
        .capacity = capacity,
        .written = 0,
        .invalid = 0,
    };
    uint64_t encoded = kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_klib_backref_copy_compute((size_t)&io, count, length, distance, remaining,
                                               lean_io_mk_world()));
    if (encoded == UINT64_MAX || io.invalid || io.written != encoded || encoded > capacity) {
        return UINT64_MAX;
    }
    return encoded;
}

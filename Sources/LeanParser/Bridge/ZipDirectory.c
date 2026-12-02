#include "../BridgeSupport.h"

typedef void (*zip_entry_fn)(void *, uint64_t, uint64_t, uint64_t, uint64_t, uint16_t, uint32_t, uint32_t);
extern lean_object *kswiftk_lean_zip_decode(size_t context, uint64_t count, uint64_t entry_limit,
                                          uint64_t total_limit, lean_object *world);

typedef struct {
    const uint8_t *bytes;
    size_t count;
    void *state;
    zip_entry_fn emit_entry;
    uint64_t *error_name;
} zip_directory_io;

uint8_t kswiftk_lean_zip_read_byte(size_t context, uint64_t offset) {
    const zip_directory_io *io = (const zip_directory_io *)context;
    return offset < io->count ? io->bytes[offset] : 0;
}

lean_object *kswiftk_lean_zip_emit_entry(size_t context, uint64_t name_start, uint64_t name_stop,
                                       uint64_t data_start, uint64_t data_stop, uint16_t method,
                                       uint32_t crc, uint32_t uncompressed_size, lean_object *world) {
    (void)world;
    const zip_directory_io *io = (const zip_directory_io *)context;
    io->emit_entry(io->state, name_start, name_stop, data_start, data_stop, method, crc, uncompressed_size);
    return lean_io_result_mk_ok(lean_box(0));
}

lean_object *kswiftk_lean_zip_set_error_name(size_t context, uint64_t start, uint64_t stop, lean_object *world) {
    (void)world;
    const zip_directory_io *io = (const zip_directory_io *)context;
    io->error_name[0] = start;
    io->error_name[1] = stop;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_decode_zip_directory(const uint8_t *bytes, size_t count, uint64_t entry_limit,
                                                uint64_t total_limit, void *state, zip_entry_fn emit_entry,
                                                uint64_t *error_name) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    zip_directory_io io = {.bytes = bytes, .count = count, .state = state,
                           .emit_entry = emit_entry, .error_name = error_name};
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_zip_decode((size_t)&io, count, entry_limit,
                                                     total_limit, lean_io_mk_world()));
}


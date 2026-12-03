#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_proto_varint_compute(size_t context, size_t count, lean_object *world);

typedef struct {
    const uint8_t *bytes;
    size_t count;
    uint64_t *value;
} proto_varint_io;

uint8_t kswiftk_lean_proto_varint_read_byte(size_t context, size_t index) {
    const proto_varint_io *io = (const proto_varint_io *)context;
    return index < io->count ? io->bytes[index] : 0;
}

lean_object *kswiftk_lean_proto_varint_write_value(size_t context, uint64_t value, lean_object *world) {
    const proto_varint_io *io = (const proto_varint_io *)context;
    *io->value = value;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_proto_varint(const uint8_t *bytes, size_t count, uint64_t *value) {
    if ((bytes == NULL && count != 0) || value == NULL || !kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    proto_varint_io io = {.bytes = bytes, .count = count, .value = value};
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_proto_varint_compute((size_t)&io, count, lean_io_mk_world()));
}


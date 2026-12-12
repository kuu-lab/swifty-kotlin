#include "../BridgeSupport.h"

typedef uint32_t (*classify_scalar_fn)(const uint8_t *, size_t);
typedef void (*emit_event_fn)(void *, size_t, size_t, size_t);

extern lean_object *kswiftk_lean_string_body_scan_compute(size_t context, size_t count, lean_object *world);

typedef struct {
    const uint8_t *bytes;
    size_t count;
    classify_scalar_fn classify;
    void *output;
    emit_event_fn emit;
} string_body_scan_io;

uint8_t kswiftk_lean_string_body_scan_byte_at(size_t context, size_t index) {
    const string_body_scan_io *io = (const string_body_scan_io *)context;
    return index < io->count ? io->bytes[index] : 0;
}

uint32_t kswiftk_lean_string_body_scan_scalar_at(size_t context, size_t index) {
    const string_body_scan_io *io = (const string_body_scan_io *)context;
    if (index >= io->count) return 0;
    uint8_t byte = io->bytes[index];
    return byte < 0x80 ? byte : io->classify(io->bytes + index, io->count - index);
}

lean_object *kswiftk_lean_string_body_scan_write(size_t context, size_t kind, size_t start,
                                                size_t end, lean_object *world) {
    (void)world;
    const string_body_scan_io *io = (const string_body_scan_io *)context;
    io->emit(io->output, kind, start, end);
    return lean_io_result_mk_ok(lean_box(0));
}

int32_t kswiftk_lean_parser_string_body_scan(const uint8_t *bytes, size_t count,
                                           classify_scalar_fn classify, void *output, emit_event_fn emit) {
    if (!kswiftk_lean_bridge_prepare_thread()) return 0;
    string_body_scan_io io = {.bytes = bytes, .count = count, .classify = classify,
                              .output = output, .emit = emit};
    lean_object *result = kswiftk_lean_string_body_scan_compute((size_t)&io, count, lean_io_mk_world());
    bool success = lean_io_result_is_ok(result);
    lean_dec_ref(result);
    return success;
}

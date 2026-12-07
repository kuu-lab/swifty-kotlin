#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_jvm_class_cursor_scan(size_t context, size_t size, size_t offset,
                                                        uint8_t width, uint64_t distance, lean_object *world);

typedef struct {
    const uint8_t *bytes;
    size_t size;
    size_t next;
    bool invalid;
} class_cursor;

uint8_t kswiftk_lean_jvm_class_cursor_byte(size_t context, size_t index) {
    class_cursor *cursor = (class_cursor *)context;
    if (index >= cursor->size) {
        cursor->invalid = true;
        return 0;
    }
    return cursor->bytes[index];
}

lean_object *kswiftk_lean_jvm_class_cursor_position(size_t context, size_t position, lean_object *world) {
    (void)world;
    ((class_cursor *)context)->next = position;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_scan_jvm_class_cursor(const uint8_t *bytes, size_t size, size_t *position,
                                                  uint8_t width, uint64_t distance) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    class_cursor cursor = {.bytes = bytes, .size = size, .next = *position, .invalid = false};
    uint64_t result = kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_jvm_class_cursor_scan((size_t)&cursor, size, *position, width, distance, lean_io_mk_world()));
    if (cursor.invalid || result == UINT64_MAX) {
        return UINT64_MAX;
    }
    *position = cursor.next;
    return result;
}

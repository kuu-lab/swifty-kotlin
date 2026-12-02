#include <string.h>

#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_integer_literal_compute(size_t context, uint8_t kind,
                                                         lean_object *bytes, lean_object *world);

lean_object *kswiftk_lean_integer_literal_write_bits(size_t context, uint64_t bits, lean_object *world) {
    (void)world;
    *(uint64_t *)context = bits;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_integer_literal(const uint8_t *bytes, size_t count, uint8_t kind, uint64_t *bits) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    lean_object *spelling = lean_alloc_sarray(1, count, count);
    if (count != 0) {
        memcpy(lean_sarray_cptr(spelling), bytes, count);
    }
    // The exported Lean function consumes the ByteArray.
    lean_object *result = kswiftk_lean_integer_literal_compute((size_t)bits, kind, spelling, lean_io_mk_world());
    return kswiftk_lean_bridge_unpack_uint64(result);
}

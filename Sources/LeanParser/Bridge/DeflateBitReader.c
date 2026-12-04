#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_deflate_bit_reader_scan(
    size_t input, size_t input_count, size_t output, size_t index, size_t bit_count,
    uint64_t buffer, uint8_t operation, size_t argument, lean_object *world);

KSWIFTK_LEAN_INTERNAL uint8_t kswiftk_lean_deflate_bit_reader_byte_at(size_t input, size_t index) {
    return ((const uint8_t *)input)[index];
}

KSWIFTK_LEAN_INTERNAL lean_object *kswiftk_lean_deflate_bit_reader_finish(
    size_t output, size_t index, size_t bit_count, uint64_t buffer, uint64_t value, lean_object *world) {
    (void)world;
    uint64_t *state = (uint64_t *)output;
    state[0] = index;
    state[1] = bit_count;
    state[2] = buffer;
    return lean_io_result_mk_ok(lean_box_uint64(value));
}

uint64_t kswiftk_lean_parser_deflate_bit_reader(
    const uint8_t *input, size_t input_count, uint64_t *output, size_t index, size_t bit_count,
    uint64_t buffer, uint8_t operation, size_t argument) {
    const uint64_t unavailable = UINT64_MAX - 1;
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return unavailable;
    }
    lean_object *result = kswiftk_lean_deflate_bit_reader_scan(
        (size_t)input, input_count, (size_t)output, index, bit_count, buffer, operation, argument,
        lean_io_mk_world());
    uint64_t value = lean_io_result_is_ok(result)
        ? lean_unbox_uint64(lean_io_result_get_value(result))
        : unavailable;
    lean_dec_ref(result);
    return value;
}

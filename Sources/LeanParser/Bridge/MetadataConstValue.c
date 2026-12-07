#include "../BridgeSupport.h"
#include <stdlib.h>
#include <string.h>

extern lean_object *kswiftk_lean_metadata_const_encode(uint8_t tag, uint64_t word, lean_obj_arg bytes);
extern lean_object *kswiftk_lean_metadata_const_decode(lean_obj_arg bytes);

static lean_object *metadata_const_input(const uint8_t *input, size_t count) {
    lean_object *bytes = lean_alloc_sarray(1, count, count);
    if (count != 0) memcpy(lean_sarray_cptr(bytes), input, count);
    return bytes;
}

static int32_t metadata_const_output(b_lean_obj_arg bytes, uint8_t **output, size_t *count) {
    size_t size = lean_sarray_size(bytes);
    *output = size == 0 ? NULL : malloc(size);
    if (size != 0 && *output == NULL) return -1;
    if (size != 0) memcpy(*output, lean_sarray_cptr(bytes), size);
    *count = size;
    return 1;
}

int32_t kswiftk_lean_parser_encode_metadata_const(
    uint8_t tag, uint64_t word, const uint8_t *input, size_t count,
    uint8_t **output, size_t *output_count
) {
    if (!kswiftk_lean_bridge_prepare_thread()) return -1;
    lean_object *result = kswiftk_lean_metadata_const_encode(tag, word, metadata_const_input(input, count));
    if (lean_is_scalar(result)) return -1;
    int32_t status = metadata_const_output(lean_ctor_get(result, 0), output, output_count);
    lean_dec(result);
    return status;
}

int32_t kswiftk_lean_parser_decode_metadata_const(
    const uint8_t *input, size_t count, uint8_t *tag, uint64_t *word,
    uint8_t **output, size_t *output_count
) {
    if (!kswiftk_lean_bridge_prepare_thread()) return -1;
    lean_object *result = kswiftk_lean_metadata_const_decode(metadata_const_input(input, count));
    if (lean_is_scalar(result)) return 0;
    lean_object *value = lean_ctor_get(result, 0);
    lean_object *payload = lean_ctor_get(value, 1);
    *tag = (uint8_t)lean_unbox(lean_ctor_get(value, 0));
    *word = lean_unbox_uint64(lean_ctor_get(payload, 0));
    int32_t status = metadata_const_output(lean_ctor_get(payload, 1), output, output_count);
    lean_dec(result);
    return status;
}

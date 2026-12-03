#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_jsonrpc_frame_compute(size_t context, size_t count,
                                                       lean_obj_arg max_body,
                                                       lean_obj_arg max_header);

typedef struct {
    const uint8_t *bytes;
    size_t count;
} jsonrpc_frame_input;

uint8_t kswiftk_lean_jsonrpc_frame_byte_at(size_t context, size_t index) {
    const jsonrpc_frame_input *input = (const jsonrpc_frame_input *)context;
    return index < input->count ? input->bytes[index] : 0;
}

uint64_t kswiftk_lean_parser_jsonrpc_frame_plan(const uint8_t *bytes, size_t count,
                                                int64_t max_body, int64_t max_header,
                                                uint64_t *output, size_t capacity) {
    if (!kswiftk_lean_bridge_prepare_thread() || capacity < 4) {
        return UINT64_MAX;
    }
    jsonrpc_frame_input input = {.bytes = bytes, .count = count};
    lean_object *max_body_obj = lean_int64_to_int(max_body);
    lean_object *max_header_obj = lean_int64_to_int(max_header);
    lean_object *plan = kswiftk_lean_jsonrpc_frame_compute(
        (size_t)&input, count, max_body_obj, max_header_obj);
    if (lean_array_size(plan) != 4) {
        lean_dec_ref(plan);
        return UINT64_MAX;
    }
    for (size_t index = 0; index < 4; ++index) {
        output[index] = lean_usize_of_nat(lean_array_get_core(plan, index));
    }
    lean_dec_ref(plan);
    return 4;
}

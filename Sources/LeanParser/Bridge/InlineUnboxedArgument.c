#include "../BridgeSupport.h"

typedef uint64_t (*inline_argument_definition_reader)(const void *, size_t, uint32_t);

struct inline_unboxed_argument_input {
    const void *instructions;
    inline_argument_definition_reader read_definition;
    const uint32_t *callees;
};

extern lean_object *kswiftk_lean_inline_unboxed_argument_compute(
    size_t context, uint64_t instruction_count, uint32_t argument, uint64_t callee_count, lean_object *world);

uint64_t kswiftk_lean_inline_argument_read_definition(size_t context, uint64_t index, uint32_t value) {
    const struct inline_unboxed_argument_input *input = (const struct inline_unboxed_argument_input *)context;
    return input->read_definition(input->instructions, index, value);
}

uint32_t kswiftk_lean_inline_argument_read_callee(size_t context, uint64_t index) {
    const struct inline_unboxed_argument_input *input = (const struct inline_unboxed_argument_input *)context;
    return input->callees[index];
}

uint64_t kswiftk_lean_parser_inline_argument_already_unboxed(
    const void *instructions, size_t instruction_count, uint32_t argument,
    inline_argument_definition_reader read_definition, const uint32_t *callees, size_t callee_count) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    const struct inline_unboxed_argument_input input = {instructions, read_definition, callees};
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_inline_unboxed_argument_compute(
        (size_t)&input, instruction_count, argument, callee_count, lean_io_mk_world()));
}

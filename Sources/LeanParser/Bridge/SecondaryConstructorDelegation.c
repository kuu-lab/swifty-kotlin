#include "../BridgeSupport.h"

typedef struct {
    size_t *keyword_index;
    size_t *arguments_start;
    size_t *arguments_end;
} secondary_constructor_delegation_output;

extern lean_object *kswiftk_lean_secondary_constructor_delegation(size_t context, size_t count, size_t start,
                                                                  lean_object *world);

lean_object *kswiftk_lean_emit_secondary_constructor_delegation(size_t context, size_t keyword_index,
                                                               size_t arguments_start, size_t arguments_end,
                                                               lean_object *world) {
    (void)world;
    parser_callbacks *callbacks = (parser_callbacks *)context;
    secondary_constructor_delegation_output *output = callbacks->feature;
    *output->keyword_index = keyword_index;
    *output->arguments_start = arguments_start;
    *output->arguments_end = arguments_end;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_secondary_constructor_delegation(
    void *state, read_token_fn read_token, size_t count, size_t start,
    size_t *keyword_index, size_t *arguments_start, size_t *arguments_end) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    secondary_constructor_delegation_output output = {
        .keyword_index = keyword_index, .arguments_start = arguments_start, .arguments_end = arguments_end,
    };
    parser_callbacks callbacks = {.state = state, .read_token = read_token, .feature = &output};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_secondary_constructor_delegation((size_t)&callbacks, count, start, lean_io_mk_world()));
}

#include "../BridgeSupport.h"

typedef uint64_t (*parse_bracket_element_fn)(void *, size_t);

typedef struct {
    parse_bracket_element_fn parse_bracket_element;
} bracket_literal_callbacks;
extern uint8_t kswiftk_lean_step_delegate_braces(uint8_t flags, uint8_t previous, uint8_t current,
                                                 uint8_t options);
extern lean_object *kswiftk_lean_scan_bracket_literal(size_t context, size_t count, size_t start,
                                                      lean_object *world);
lean_object *kswiftk_lean_parse_bracket_element(size_t context, size_t index, lean_object *world) {
    (void)world;
    parser_callbacks *callbacks = (parser_callbacks *)context;
    bracket_literal_callbacks *feature = (bracket_literal_callbacks *)callbacks->feature;
    return lean_io_result_mk_ok(lean_box_uint64(feature->parse_bracket_element(callbacks->state, index)));
}

uint64_t kswiftk_lean_parser_scan_bracket_literal(void *state, read_token_fn read_token,
                                                  parse_bracket_element_fn parse_bracket_element,
                                                  size_t count, size_t start) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    bracket_literal_callbacks feature = {.parse_bracket_element = parse_bracket_element};
    parser_callbacks callbacks = {
        .state = state, .read_token = read_token, .feature = &feature
    };
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_scan_bracket_literal((size_t)&callbacks, count, start,
                                                               lean_io_mk_world()));
}

int32_t kswiftk_lean_parser_step_delegate_braces(uint8_t flags, uint8_t previous, uint8_t current,
                                                uint8_t options) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return -1;
    }
    return kswiftk_lean_step_delegate_braces(flags, previous, current, options);
}


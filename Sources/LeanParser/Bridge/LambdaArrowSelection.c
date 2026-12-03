#include "../BridgeSupport.h"

typedef uint8_t (*lambda_arrow_prefix_valid_fn)(void *, size_t);

typedef struct {
    lambda_arrow_prefix_valid_fn prefix_valid;
} lambda_arrow_selection_feature;

extern uint64_t kswiftk_lean_lambda_arrow_selection(size_t context, size_t count);

uint8_t kswiftk_lean_lambda_arrow_prefix_valid(size_t context, size_t end_index) {
    parser_callbacks *callbacks = (parser_callbacks *)context;
    lambda_arrow_selection_feature *feature = (lambda_arrow_selection_feature *)callbacks->feature;
    return feature->prefix_valid(callbacks->state, end_index);
}

uint64_t kswiftk_lean_parser_lambda_arrow_selection(void *state, read_token_fn read_token,
                                                    lambda_arrow_prefix_valid_fn prefix_valid,
                                                    size_t count) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    lambda_arrow_selection_feature feature = {.prefix_valid = prefix_valid};
    parser_callbacks callbacks = {.state = state, .read_token = read_token, .feature = &feature};
    return kswiftk_lean_lambda_arrow_selection((size_t)&callbacks, count);
}

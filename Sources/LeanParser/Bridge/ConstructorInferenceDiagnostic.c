#include "../BridgeSupport.h"

typedef uint8_t (*constructor_inference_read_fn)(const void *, size_t, uint8_t);

typedef struct {
    const void *state;
    constructor_inference_read_fn read;
} constructor_inference_callbacks;

extern uint64_t kswiftk_lean_constructor_inference_first_diagnostic(size_t context, size_t count);

uint8_t kswiftk_lean_constructor_inference_read(size_t context, size_t index, uint8_t read_evidence) {
    const constructor_inference_callbacks *callbacks = (const constructor_inference_callbacks *)context;
    return callbacks->read(callbacks->state, index, read_evidence);
}

uint64_t kswiftk_lean_parser_constructor_inference_first_diagnostic(
    size_t count, const void *state, constructor_inference_read_fn read
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    const constructor_inference_callbacks callbacks = {.state = state, .read = read};
    return kswiftk_lean_constructor_inference_first_diagnostic((size_t)&callbacks, count);
}

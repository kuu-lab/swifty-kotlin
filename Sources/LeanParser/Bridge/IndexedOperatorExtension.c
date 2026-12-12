#include "../BridgeSupport.h"

typedef uint8_t (*indexed_extension_query_fn)(const void *, size_t);

typedef struct {
    const void *state;
    indexed_extension_query_fn query;
} indexed_extension_callbacks;

extern uint8_t kswiftk_lean_indexed_operator_extension_compute(
    uint8_t mode, size_t argument, size_t context
);

uint8_t kswiftk_lean_indexed_operator_extension_query(size_t context, size_t index) {
    const indexed_extension_callbacks *callbacks = (const indexed_extension_callbacks *)context;
    return callbacks->query(callbacks->state, index);
}

uint8_t kswiftk_lean_parser_indexed_operator_extension(
    uint8_t mode, size_t argument, const void *state, indexed_extension_query_fn query
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT8_MAX;
    }
    const indexed_extension_callbacks callbacks = {.state = state, .query = query};
    return kswiftk_lean_indexed_operator_extension_compute(mode, argument, (size_t)&callbacks);
}

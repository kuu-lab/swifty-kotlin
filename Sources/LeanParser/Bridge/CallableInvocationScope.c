#include "../BridgeSupport.h"

typedef size_t (*scope_query_fn)(const void *, uint8_t, size_t);

typedef struct {
    const void *state;
    scope_query_fn query;
} scope_callbacks;

extern uint8_t kswiftk_lean_callable_invocation_scope_compute(size_t context, uint8_t is_local);

size_t kswiftk_lean_callable_invocation_scope_query(size_t context, uint8_t kind, size_t index) {
    const scope_callbacks *callbacks = (const scope_callbacks *)context;
    return callbacks->query(callbacks->state, kind, index);
}

uint8_t kswiftk_lean_parser_callable_invocation_scope(uint8_t is_local, const void *state, scope_query_fn query) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT8_MAX;
    }
    scope_callbacks callbacks = {.state = state, .query = query};
    return kswiftk_lean_callable_invocation_scope_compute((size_t)&callbacks, is_local);
}

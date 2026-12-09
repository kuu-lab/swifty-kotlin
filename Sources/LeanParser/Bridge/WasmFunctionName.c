#include "../BridgeSupport.h"

typedef uint64_t (*wasm_function_name_query_fn)(const void *, uint8_t, uint64_t);

typedef struct {
    const void *state;
    wasm_function_name_query_fn query;
} wasm_function_name_context;

extern uint64_t kswiftk_lean_wasm_function_name_end(size_t context, uint64_t end_offset);

KSWIFTK_LEAN_INTERNAL uint64_t kswiftk_lean_wasm_function_name_query(
    size_t context, uint8_t kind, uint64_t end_offset) {
    const wasm_function_name_context *callbacks = (const wasm_function_name_context *)context;
    return callbacks->query(callbacks->state, kind, end_offset);
}

uint64_t kswiftk_lean_parser_wasm_function_name(
    const void *state, wasm_function_name_query_fn query, uint64_t end_offset) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    wasm_function_name_context context = {state, query};
    return kswiftk_lean_wasm_function_name_end((size_t)&context, end_offset);
}

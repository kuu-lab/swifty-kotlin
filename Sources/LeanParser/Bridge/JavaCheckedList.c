#include "../BridgeSupport.h"

typedef uint64_t (*java_checked_list_arity_fn)(void *, size_t);

typedef struct {
    const uint64_t *input;
    void *projection;
    java_checked_list_arity_fn arity;
} java_checked_list_context;

extern uint64_t kswiftk_lean_java_checked_list_compute(size_t context, uint64_t input_count);

uint64_t kswiftk_lean_java_checked_list_read(size_t context, uint64_t offset) {
    return ((const java_checked_list_context *)context)->input[offset];
}

uint64_t kswiftk_lean_java_checked_list_arity(size_t context, size_t index) {
    const java_checked_list_context *search = (const java_checked_list_context *)context;
    return search->arity(search->projection, index);
}

uint64_t kswiftk_lean_parser_java_checked_list(const uint64_t *input, size_t input_count,
                                               void *projection, java_checked_list_arity_fn arity) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    java_checked_list_context context = {input, projection, arity};
    return kswiftk_lean_java_checked_list_compute((size_t)&context, input_count);
}

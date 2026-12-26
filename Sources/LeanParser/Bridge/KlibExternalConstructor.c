#include "../BridgeSupport.h"

typedef uint64_t (*read_arity_fn)(void *, uint64_t);
typedef uint8_t (*read_compatibility_fn)(void *, uint64_t, uint64_t);

typedef struct {
    void *state;
    read_arity_fn arity;
    read_compatibility_fn compatibility;
} constructor_facts;

uint64_t kswiftk_lean_klib_external_constructor_read_arity(size_t context, uint64_t candidate) {
    constructor_facts *facts = (constructor_facts *)context;
    return facts->arity(facts->state, candidate);
}

uint8_t kswiftk_lean_klib_external_constructor_read_compatibility(
    size_t context, uint64_t candidate, uint64_t argument
) {
    constructor_facts *facts = (constructor_facts *)context;
    return facts->compatibility(facts->state, candidate, argument);
}

uint64_t kswiftk_lean_parser_klib_external_constructor_select(
    uint64_t argument_count, uint64_t candidate_count, void *state,
    read_arity_fn arity, read_compatibility_fn compatibility
) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;
    constructor_facts facts = {state, arity, compatibility};
    return kswiftk_lean_klib_external_constructor_select((size_t)&facts, argument_count, candidate_count);
}

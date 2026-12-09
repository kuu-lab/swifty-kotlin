#include "../BridgeSupport.h"

extern uint8_t kswiftk_lean_collection_literal_of_invalid_site(uint8_t is_companion_member);
extern lean_object *kswiftk_lean_collection_literal_of_targets(
    size_t context, uint64_t input_count, lean_object *world);

uint8_t kswiftk_lean_parser_collection_literal_of_invalid_site(uint8_t is_companion_member) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT8_MAX;
    }
    return kswiftk_lean_collection_literal_of_invalid_site(is_companion_member);
}

uint64_t kswiftk_lean_parser_collection_literal_of_targets(
    const uint64_t *input, size_t input_count, uint64_t *output, size_t capacity) {
    return kswiftk_lean_bridge_run_word_plan(input, input_count, output, capacity,
                                             kswiftk_lean_collection_literal_of_targets);
}

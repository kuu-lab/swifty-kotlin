#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_loop_exit_initialization_compute(size_t context, uint64_t input_count, lean_object *world);

uint64_t kswiftk_lean_parser_loop_exit_initialization(const uint64_t *input, size_t input_count,
                                                      uint64_t *output, size_t capacity) {
    return kswiftk_lean_bridge_run_word_plan(input, input_count, output, capacity,
                                             kswiftk_lean_loop_exit_initialization_compute);
}

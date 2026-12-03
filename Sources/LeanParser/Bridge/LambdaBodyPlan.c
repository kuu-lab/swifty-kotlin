#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_lambda_body_statement_plan_compute(size_t context, uint64_t input_count, lean_object *world);
extern lean_object *kswiftk_lean_lambda_body_block_action_compute(size_t context, uint64_t input_count, lean_object *world);

uint64_t kswiftk_lean_parser_lambda_body_statement_plan(const uint64_t *input, size_t input_count,
                                                        uint64_t *output, size_t capacity) {
    return kswiftk_lean_bridge_run_word_plan(input, input_count, output, capacity,
                                             kswiftk_lean_lambda_body_statement_plan_compute);
}

uint64_t kswiftk_lean_parser_lambda_body_block_action(const uint64_t *input, size_t input_count,
                                                      uint64_t *output, size_t capacity) {
    return kswiftk_lean_bridge_run_word_plan(input, input_count, output, capacity,
                                             kswiftk_lean_lambda_body_block_action_compute);
}

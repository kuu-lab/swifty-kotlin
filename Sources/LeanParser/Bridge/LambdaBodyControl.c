#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_lambda_body_statement_step(uint8_t stage, uint8_t attempt_succeeded,
                                                        uint8_t leading_val_var, uint8_t recovery_name_available,
                                                        uint8_t local_decl_diagnostics_changed);
extern uint64_t kswiftk_lean_lambda_body_plan(uint8_t ranges_empty, uint8_t statements_empty,
                                              uint8_t has_statement_only_body, uint8_t single_range_at_zero,
                                              uint8_t first_statement_plain);

uint64_t kswiftk_lean_parser_lambda_body_statement_step(uint8_t stage, uint8_t attempt_succeeded,
                                                        uint8_t leading_val_var, uint8_t recovery_name_available,
                                                        uint8_t local_decl_diagnostics_changed) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_lambda_body_statement_step(stage, attempt_succeeded, leading_val_var,
                                                   recovery_name_available, local_decl_diagnostics_changed);
}

uint64_t kswiftk_lean_parser_lambda_body_plan(uint8_t ranges_empty, uint8_t statements_empty,
                                              uint8_t has_statement_only_body, uint8_t single_range_at_zero,
                                              uint8_t first_statement_plain) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_lambda_body_plan(ranges_empty, statements_empty, has_statement_only_body,
                                         single_range_at_zero, first_statement_plain);
}

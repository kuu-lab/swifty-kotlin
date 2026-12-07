#include "../BridgeSupport.h"

extern uint8_t kswiftk_lean_jvm_imported_context_arguments_compute(
    uint64_t context_count, uint64_t source_count, uint64_t signature_context_count,
    uint64_t signature_parameter_count, uint8_t has_receiver, uint8_t has_context_mapping);

uint8_t kswiftk_lean_parser_jvm_imported_context_arguments(
    uint64_t context_count, uint64_t source_count, uint64_t signature_context_count,
    uint64_t signature_parameter_count, uint8_t has_receiver, uint8_t has_context_mapping
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT8_MAX;
    }
    return kswiftk_lean_jvm_imported_context_arguments_compute(
        context_count, source_count, signature_context_count, signature_parameter_count,
        has_receiver, has_context_mapping);
}

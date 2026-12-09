#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_type_signature_encoding_compute(
    size_t context, size_t input_count, lean_object *world);

int32_t kswiftk_lean_parser_type_signature_encoding(
    uint32_t version, const uint64_t *input, size_t input_count, uint64_t *output,
    size_t output_capacity, size_t *written_count) {
    return kswiftk_lean_bridge_run_batch(
        version, input, input_count, output, output_capacity, written_count,
        kswiftk_lean_type_signature_encoding_compute);
}

extern uint8_t kswiftk_lean_type_signature_value_class_policy(
    uint8_t nullability_tag, uint8_t unbox, uint8_t preserve_platform);

uint8_t kswiftk_lean_parser_type_signature_value_class_policy(
    uint8_t nullability_tag, uint8_t unbox, uint8_t preserve_platform) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 2;
    }
    return kswiftk_lean_type_signature_value_class_policy(nullability_tag, unbox, preserve_platform);
}

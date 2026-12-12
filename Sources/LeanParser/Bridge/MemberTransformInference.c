#include "../BridgeSupport.h"

extern uint32_t kswiftk_lean_member_transform_inference_compute(
    uint8_t operation,
    uint8_t expected_useful,
    uint8_t expected_sequence,
    uint8_t iterable_available,
    uint8_t sequence_available,
    uint8_t is_fallback,
    uint8_t emitted_error
);

uint32_t kswiftk_lean_member_transform_inference(
    uint8_t operation,
    uint8_t expected_useful,
    uint8_t expected_sequence,
    uint8_t iterable_available,
    uint8_t sequence_available,
    uint8_t is_fallback,
    uint8_t emitted_error
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT32_MAX;
    }
    return kswiftk_lean_member_transform_inference_compute(
        operation,
        expected_useful,
        expected_sequence,
        iterable_available,
        sequence_available,
        is_fallback,
        emitted_error
    );
}

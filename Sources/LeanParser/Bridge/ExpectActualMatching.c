#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_expect_actual_order_compute(size_t, size_t, lean_object *);
extern lean_object *kswiftk_lean_expect_actual_candidates_compute(size_t, size_t, lean_object *);
extern lean_object *kswiftk_lean_expect_actual_missing_compute(uint8_t, uint8_t, uint8_t, lean_object *);

int32_t kswiftk_lean_batch_expect_actual_order(uint32_t version, const uint64_t *input,
                                             size_t input_count, uint64_t *output,
                                             size_t output_capacity, size_t *written_count) {
    return kswiftk_lean_bridge_run_batch(version, input, input_count, output,
                                       output_capacity, written_count, kswiftk_lean_expect_actual_order_compute);
}

int32_t kswiftk_lean_batch_expect_actual_candidates(uint32_t version, const uint64_t *input,
                                                  size_t input_count, uint64_t *output,
                                                  size_t output_capacity, size_t *written_count) {
    return kswiftk_lean_bridge_run_batch(version, input, input_count, output,
                                       output_capacity, written_count, kswiftk_lean_expect_actual_candidates_compute);
}

uint64_t kswiftk_lean_parser_expect_actual_missing(
    uint8_t common_module, uint8_t has_direct_actual, uint8_t optional_expectation
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_expect_actual_missing_compute(
        common_module, has_direct_actual, optional_expectation, lean_io_mk_world()
    ));
}

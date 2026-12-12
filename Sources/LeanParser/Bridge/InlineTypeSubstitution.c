#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_inline_type_substitution_compute(size_t context,
                                                                  size_t input_count,
                                                                  lean_object *world);

int32_t kswiftk_lean_batch_inline_type_substitution(uint32_t version,
                                                    const uint64_t *input, size_t input_count,
                                                    uint64_t *output, size_t output_capacity,
                                                    size_t *written_count) {
    return kswiftk_lean_bridge_run_batch(version, input, input_count, output, output_capacity,
                                        written_count, kswiftk_lean_inline_type_substitution_compute);
}

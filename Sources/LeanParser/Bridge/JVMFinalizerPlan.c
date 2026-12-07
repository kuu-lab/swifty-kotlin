#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_jvm_exited_finalizer_indices(size_t, size_t, lean_object *);
extern lean_object *kswiftk_lean_jvm_live_finalizer_regions(size_t, size_t, lean_object *);

int32_t kswiftk_lean_batch_jvm_exited_finalizer_indices(
    uint32_t version, const uint64_t *input, size_t input_count, uint64_t *output,
    size_t output_capacity, size_t *written_count) {
    return kswiftk_lean_bridge_run_batch(version, input, input_count, output, output_capacity,
                                        written_count, kswiftk_lean_jvm_exited_finalizer_indices);
}

int32_t kswiftk_lean_batch_jvm_live_finalizer_regions(
    uint32_t version, const uint64_t *input, size_t input_count, uint64_t *output,
    size_t output_capacity, size_t *written_count) {
    return kswiftk_lean_bridge_run_batch(version, input, input_count, output, output_capacity,
                                        written_count, kswiftk_lean_jvm_live_finalizer_regions);
}

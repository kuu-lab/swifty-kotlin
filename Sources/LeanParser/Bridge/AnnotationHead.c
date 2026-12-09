#include "../BridgeSupport.h"

typedef void (*emit_annotation_head_fn)(void *, size_t, size_t, size_t, size_t);

typedef struct {
    emit_annotation_head_fn emit_head;
} annotation_head_callbacks;

extern lean_object *kswiftk_lean_annotation_head(size_t context, size_t count, size_t start,
                                                uint8_t allow_use_site_target, lean_object *world);

lean_object *kswiftk_lean_emit_annotation_head(size_t context, size_t name_start, size_t name_end,
                                               size_t target_index, size_t invalid_target_index,
                                               lean_object *world) {
    (void)world;
    parser_callbacks *callbacks = (parser_callbacks *)context;
    annotation_head_callbacks *feature = callbacks->feature;
    feature->emit_head(callbacks->state, name_start, name_end, target_index, invalid_target_index);
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_annotation_head(void *state, read_token_fn read_token, emit_annotation_head_fn emit_head,
                                            size_t count, size_t start, uint8_t allow_use_site_target) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    annotation_head_callbacks feature = {.emit_head = emit_head};
    parser_callbacks callbacks = {.state = state, .read_token = read_token, .feature = &feature};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_annotation_head((size_t)&callbacks, count, start, allow_use_site_target, lean_io_mk_world()));
}

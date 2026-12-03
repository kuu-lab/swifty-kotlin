#include "../BridgeSupport.h"

typedef void (*emit_primary_constructor_header_item_fn)(void *, uint8_t, size_t, size_t, size_t,
                                                        size_t, size_t);

typedef struct {
    emit_primary_constructor_header_item_fn emit_item;
} primary_constructor_header_callbacks;

extern lean_object *kswiftk_lean_primary_constructor_header(size_t context, size_t count, size_t start,
                                                           lean_object *world);

lean_object *kswiftk_lean_emit_primary_constructor_header_item(
    size_t context, uint8_t is_annotation, size_t start, size_t name_start, size_t name_end,
    size_t arguments_start, size_t end, lean_object *world) {
    (void)world;
    parser_callbacks *callbacks = (parser_callbacks *)context;
    primary_constructor_header_callbacks *feature = callbacks->feature;
    feature->emit_item(callbacks->state, is_annotation, start, name_start, name_end, arguments_start, end);
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_primary_constructor_header(
    void *state, read_token_fn read_token, emit_primary_constructor_header_item_fn emit_item,
    size_t count, size_t start) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    primary_constructor_header_callbacks feature = {.emit_item = emit_item};
    parser_callbacks callbacks = {.state = state, .read_token = read_token, .feature = &feature};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_primary_constructor_header((size_t)&callbacks, count, start, lean_io_mk_world()));
}

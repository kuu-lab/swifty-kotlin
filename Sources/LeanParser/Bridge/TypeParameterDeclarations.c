#include "../BridgeSupport.h"

typedef uint64_t (*process_type_parameter_event_fn)(void *, size_t, size_t, size_t, size_t, size_t);

typedef struct {
    process_type_parameter_event_fn process_event;
} type_parameter_callbacks;

extern lean_object *kswiftk_lean_scan_type_parameter_declarations(size_t context, size_t count,
                                                                  size_t start, lean_object *world);
lean_object *kswiftk_lean_process_type_parameter_event(size_t context, size_t action, size_t index,
                                                       size_t bound_start, size_t bound_end,
                                                       size_t metadata, lean_object *world) {
    (void)world;
    parser_callbacks *callbacks = (parser_callbacks *)context;
    type_parameter_callbacks *feature = (type_parameter_callbacks *)callbacks->feature;
    return lean_io_result_mk_ok(lean_box_uint64(feature->process_event(
        callbacks->state, action, index, bound_start, bound_end, metadata)));
}

uint64_t kswiftk_lean_parser_scan_type_parameter_declarations(
    void *state, read_token_fn read_token, process_type_parameter_event_fn process_event,
    size_t count, size_t start) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    type_parameter_callbacks feature = {.process_event = process_event};
    parser_callbacks callbacks = {.state = state, .read_token = read_token, .feature = &feature};
    return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_scan_type_parameter_declarations(
        (size_t)&callbacks, count, start, lean_io_mk_world()));
}


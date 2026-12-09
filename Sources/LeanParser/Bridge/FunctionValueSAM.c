#include "../BridgeSupport.h"

typedef uint64_t (*sam_query_fn)(void *, uint8_t, uint64_t, uint64_t);

typedef struct {
    void *swift_context;
    sam_query_fn query;
    uint64_t *function;
    uint64_t *interface;
} function_value_sam_io;

extern lean_object *kswiftk_lean_function_value_sam_plan(size_t context, uint8_t operation,
                                                         uint64_t input, lean_object *world);

lean_object *kswiftk_lean_function_value_sam_query(size_t context, uint8_t operation,
                                                   uint64_t first, uint64_t second, lean_object *world) {
    (void)world;
    function_value_sam_io *io = (function_value_sam_io *)context;
    return lean_io_result_mk_ok(lean_box_uint64(io->query(io->swift_context, operation, first, second)));
}

lean_object *kswiftk_lean_function_value_sam_write_binding(size_t context, uint64_t function,
                                                           uint64_t interface, lean_object *world) {
    (void)world;
    function_value_sam_io *io = (function_value_sam_io *)context;
    *io->function = function;
    *io->interface = interface;
    return lean_io_result_mk_ok(lean_box(0));
}

uint64_t kswiftk_lean_parser_function_value_sam_plan_v1(uint8_t operation, uint64_t input,
                                                        void *swift_context, sam_query_fn query,
                                                        uint64_t *function, uint64_t *interface) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    function_value_sam_io io = {swift_context, query, function, interface};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_function_value_sam_plan((size_t)&io, operation, input, lean_io_mk_world()));
}

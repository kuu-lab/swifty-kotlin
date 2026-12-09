#include "../BridgeSupport.h"

typedef uint64_t (*lateinit_query_fn)(const void *, uint8_t, uint64_t);

typedef struct {
    const void *context;
    lateinit_query_fn query;
} lateinit_queries;

extern lean_object *kswiftk_lean_lateinit_is_initialized_compute(
    size_t, uint8_t, uint64_t, uint64_t, size_t, lean_object *
);

lean_object *kswiftk_lean_lateinit_is_initialized_query(
    size_t context, uint8_t kind, uint64_t id, lean_object *world
) {
    (void)world;
    const lateinit_queries *queries = (const lateinit_queries *)context;
    return lean_io_result_mk_ok(lean_box_uint64(queries->query(queries->context, kind, id)));
}

int32_t kswiftk_lean_parser_lateinit_is_initialized(
    const void *context, uint8_t literal, uint64_t file, uint64_t scope,
    size_t count, lateinit_query_fn query
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return -1;
    }
    const lateinit_queries queries = {.context = context, .query = query};
    lean_object *result = kswiftk_lean_lateinit_is_initialized_compute(
        (size_t)&queries, literal, file, scope, count, lean_io_mk_world()
    );
    int32_t decision = lean_io_result_is_ok(result)
        ? (int32_t)lean_unbox(lean_io_result_get_value(result)) : -1;
    lean_dec_ref(result);
    return decision;
}

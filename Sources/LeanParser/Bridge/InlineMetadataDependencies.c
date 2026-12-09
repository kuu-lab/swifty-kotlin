#include "../BridgeSupport.h"

typedef size_t (*load_row_fn)(void *, uint64_t);
typedef uint64_t (*read_edge_fn)(void *, size_t);
typedef void (*emit_symbol_fn)(void *, uint32_t);

typedef struct {
    const uint64_t *roots;
    void *state;
    load_row_fn load_row;
    read_edge_fn read_edge;
    emit_symbol_fn emit_symbol;
} inline_metadata_query;

extern lean_object *kswiftk_lean_inline_metadata_dependencies_compute(size_t, size_t, lean_object *);

uint64_t kswiftk_lean_inline_metadata_root(size_t context, size_t index) {
    const inline_metadata_query *query = (const inline_metadata_query *)context;
    return query->roots[index];
}

lean_object *kswiftk_lean_inline_metadata_load_row(size_t context, uint64_t node, lean_object *world) {
    (void)world;
    const inline_metadata_query *query = (const inline_metadata_query *)context;
    return lean_io_result_mk_ok(lean_box_usize(query->load_row(query->state, node)));
}

lean_object *kswiftk_lean_inline_metadata_read_edge(size_t context, size_t index, lean_object *world) {
    (void)world;
    const inline_metadata_query *query = (const inline_metadata_query *)context;
    return lean_io_result_mk_ok(lean_box_uint64(query->read_edge(query->state, index)));
}

lean_object *kswiftk_lean_inline_metadata_emit_symbol(size_t context, uint32_t symbol, lean_object *world) {
    (void)world;
    const inline_metadata_query *query = (const inline_metadata_query *)context;
    query->emit_symbol(query->state, symbol);
    return lean_io_result_mk_ok(lean_box(0));
}

int32_t kswiftk_lean_inline_metadata_dependencies(
    const uint64_t *roots, size_t root_count, void *state,
    load_row_fn load_row, read_edge_fn read_edge, emit_symbol_fn emit_symbol
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    inline_metadata_query query = {roots, state, load_row, read_edge, emit_symbol};
    lean_object *result = kswiftk_lean_inline_metadata_dependencies_compute(
        (size_t)&query, root_count, lean_io_mk_world()
    );
    bool ok = lean_io_result_is_ok(result);
    lean_dec_ref(result);
    return ok ? 1 : 0;
}

#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_maven_traversal_compute(size_t context, size_t root_count,
                                                        size_t excluded_count, lean_object *world);

typedef uint8_t (*read_edge_fn)(void *, size_t, uint64_t *, uint64_t *);
typedef size_t (*load_descriptor_fn)(void *, uint64_t, size_t *);
typedef void (*emit_request_fn)(void *, uint64_t, uint8_t);
typedef void (*finish_module_fn)(void *, uint64_t);

typedef struct {
    void *swift_context;
    const uint64_t *excluded;
    read_edge_fn read_edge;
    load_descriptor_fn load_descriptor;
    emit_request_fn emit_request;
    finish_module_fn finish_module;
} maven_traversal_io;

static lean_object *pair(lean_object *first, lean_object *second) {
    lean_object *result = lean_alloc_ctor(0, 2, 0);
    lean_ctor_set(result, 0, first);
    lean_ctor_set(result, 1, second);
    return result;
}

uint64_t kswiftk_lean_maven_traversal_read_excluded(size_t context, size_t index) {
    maven_traversal_io *io = (maven_traversal_io *)context;
    return io->excluded[index];
}

lean_object *kswiftk_lean_maven_traversal_read_edge(size_t context, size_t index, lean_object *world) {
    (void)world;
    maven_traversal_io *io = (maven_traversal_io *)context;
    uint64_t module, version;
    uint8_t strict = io->read_edge(io->swift_context, index, &module, &version);
    return lean_io_result_mk_ok(pair(lean_box_uint64(module), pair(lean_box_uint64(version), lean_box(strict))));
}

lean_object *kswiftk_lean_maven_traversal_emit_request(size_t context, uint64_t version,
                                                      uint8_t strict, lean_object *world) {
    (void)world;
    maven_traversal_io *io = (maven_traversal_io *)context;
    io->emit_request(io->swift_context, version, strict);
    return lean_io_result_mk_ok(lean_box(0));
}

lean_object *kswiftk_lean_maven_traversal_load_descriptor(size_t context, uint64_t module,
                                                         lean_object *world) {
    (void)world;
    maven_traversal_io *io = (maven_traversal_io *)context;
    size_t constraint_count = 0;
    size_t count = io->load_descriptor(io->swift_context, module, &constraint_count);
    return lean_io_result_mk_ok(pair(lean_box_usize(count), lean_box_usize(constraint_count)));
}

lean_object *kswiftk_lean_maven_traversal_finish_module(size_t context, uint64_t module, lean_object *world) {
    (void)world;
    maven_traversal_io *io = (maven_traversal_io *)context;
    io->finish_module(io->swift_context, module);
    return lean_io_result_mk_ok(lean_box(0));
}

int32_t kswiftk_lean_parser_maven_dependency_traversal(
    void *context, size_t root_count, const uint64_t *excluded, size_t excluded_count,
    read_edge_fn read_edge, load_descriptor_fn load_descriptor, emit_request_fn emit_request,
    finish_module_fn finish_module
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    maven_traversal_io io = {
        .swift_context = context, .excluded = excluded, .read_edge = read_edge,
        .load_descriptor = load_descriptor, .emit_request = emit_request, .finish_module = finish_module,
    };
    lean_object *result = kswiftk_lean_maven_traversal_compute(
        (size_t)&io, root_count, excluded_count, lean_io_mk_world()
    );
    bool ok = lean_io_result_is_ok(result);
    lean_dec_ref(result);
    return ok;
}

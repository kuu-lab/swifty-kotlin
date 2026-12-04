#include "../BridgeSupport.h"

typedef void (*channel_bound_emit_fn)(void *, uint32_t);
typedef uint32_t (*channel_bound_query_fn)(void *, uint8_t, uint32_t, void *, channel_bound_emit_fn);

typedef struct {
    void *state;
    channel_bound_query_fn query;
} channel_bound_callbacks;

extern lean_object *kswiftk_lean_find_channel_upper_bound(size_t context, uint32_t root, lean_object *world);

static void emit_word(void *state, uint32_t value) {
    lean_object **words = state;
    *words = lean_array_push(*words, lean_box_uint32(value));
}

lean_object *kswiftk_lean_channel_bound_word(size_t context, uint8_t operation, uint32_t id, lean_object *world) {
    (void)world;
    channel_bound_callbacks *callbacks = (channel_bound_callbacks *)context;
    uint32_t word = callbacks->query(callbacks->state, operation, id, NULL, NULL);
    return lean_io_result_mk_ok(lean_box_uint32(word));
}

lean_object *kswiftk_lean_channel_bound_words(size_t context, uint8_t operation, uint32_t id, lean_object *world) {
    (void)world;
    channel_bound_callbacks *callbacks = (channel_bound_callbacks *)context;
    lean_object *words = lean_mk_empty_array();
    callbacks->query(callbacks->state, operation, id, &words, emit_word);
    return lean_io_result_mk_ok(words);
}

uint64_t kswiftk_lean_parser_channel_upper_bound(void *state, channel_bound_query_fn query, uint32_t root) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX;
    }
    channel_bound_callbacks callbacks = {.state = state, .query = query};
    return kswiftk_lean_bridge_unpack_uint64(
        kswiftk_lean_find_channel_upper_bound((size_t)&callbacks, root, lean_io_mk_world()));
}

#include "../BridgeSupport.h"

typedef uint8_t (*upper_bound_kind_fn)(void *, size_t);
typedef uint8_t (*upper_bound_subtype_fn)(void *, size_t, size_t);
typedef void (*upper_bound_emit_fn)(void *, size_t, size_t);

typedef struct {
    void *state;
    upper_bound_kind_fn kind;
    upper_bound_subtype_fn is_subtype;
    upper_bound_emit_fn emit;
} upper_bound_callbacks;

extern lean_object *kswiftk_lean_conflicting_class_upper_bounds(
    size_t context, size_t count, lean_object *world);

lean_object *kswiftk_lean_class_upper_bound_kind(size_t context, size_t index, lean_object *world) {
    const upper_bound_callbacks *callbacks = (const upper_bound_callbacks *)context;
    return lean_io_result_mk_ok(lean_box(callbacks->kind(callbacks->state, index)));
}

lean_object *kswiftk_lean_class_upper_bound_is_subtype(
    size_t context, size_t left, size_t right, lean_object *world
) {
    const upper_bound_callbacks *callbacks = (const upper_bound_callbacks *)context;
    return lean_io_result_mk_ok(lean_box(callbacks->is_subtype(callbacks->state, left, right)));
}

lean_object *kswiftk_lean_emit_conflicting_class_upper_bounds(
    size_t context, size_t left, size_t right, lean_object *world
) {
    const upper_bound_callbacks *callbacks = (const upper_bound_callbacks *)context;
    callbacks->emit(callbacks->state, left, right);
    return lean_io_result_mk_ok(lean_box(0));
}

uint8_t kswiftk_lean_parser_conflicting_class_upper_bounds(
    void *state, size_t count, upper_bound_kind_fn kind,
    upper_bound_subtype_fn is_subtype, upper_bound_emit_fn emit
) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return 0;
    }
    upper_bound_callbacks callbacks = {.state = state, .kind = kind, .is_subtype = is_subtype, .emit = emit};
    lean_object *result = kswiftk_lean_conflicting_class_upper_bounds((size_t)&callbacks, count, lean_io_mk_world());
    uint8_t ok = lean_io_result_is_ok(result);
    lean_dec_ref(result);
    return ok;
}

#include "../BridgeSupport.h"

typedef void (*write_text_fn)(void *, const uint8_t *, size_t);
typedef void (*resolve_type_fn)(void *, uint64_t, void *, write_text_fn);

typedef struct {
    const uint64_t *input;
    void *state;
    resolve_type_fn resolve;
} callable_signature_context;

extern lean_object *kswiftk_lean_klib_callable_compute(size_t context, uint8_t flags,
                                                       size_t context_count, size_t value_count,
                                                       lean_object *world);

uint64_t kswiftk_lean_klib_callable_input(size_t context, size_t offset) {
    const callable_signature_context *callable = (const callable_signature_context *)context;
    return callable->input[offset];
}

static void set_text(void *slot, const uint8_t *bytes, size_t count) {
    lean_object **text = slot;
    *text = lean_mk_string_from_bytes_unchecked(count == 0 ? "" : (const char *)bytes, count);
}

lean_object *kswiftk_lean_klib_callable_resolve(size_t context, uint64_t index, lean_object *world) {
    (void)world;
    const callable_signature_context *callable = (const callable_signature_context *)context;
    lean_object *text = NULL;
    callable->resolve(callable->state, index, &text, set_text);
    if (text == NULL) return lean_io_result_mk_ok(lean_box(0));
    lean_object *some = lean_alloc_ctor(1, 1, 0);
    lean_ctor_set(some, 0, text);
    return lean_io_result_mk_ok(some);
}

// input: extension index, return index, context indices, then (declared, vararg) pairs.
// Status 0 is a skipped declaration, 1 is a signature, and -1 is a bridge failure.
int32_t kswiftk_lean_klib_callable_signature(const uint64_t *input, size_t input_count, uint8_t flags,
                                            size_t context_count, void *state, resolve_type_fn resolve,
                                            write_text_fn emit) {
    if (input == NULL || input_count < 2 || context_count > input_count - 2 ||
        (input_count - 2 - context_count) % 2 != 0 || flags > 7 || resolve == NULL ||
        emit == NULL || !kswiftk_lean_bridge_prepare_thread()) return -1;
    callable_signature_context context = {.input = input, .state = state, .resolve = resolve};
    size_t value_count = (input_count - 2 - context_count) / 2;
    lean_object *result = kswiftk_lean_klib_callable_compute((size_t)&context, flags,
                                                            context_count, value_count, lean_io_mk_world());
    if (!lean_io_result_is_ok(result)) {
        lean_dec_ref(result);
        return -1;
    }
    lean_object *signature = lean_io_result_get_value(result);
    int32_t status = 0;
    if (!lean_is_scalar(signature)) {
        lean_object *text = lean_ctor_get(signature, 0);
        emit(state, (const uint8_t *)lean_string_cstr(text), lean_string_size(text) - 1);
        status = 1;
    }
    lean_dec_ref(result);
    return status;
}

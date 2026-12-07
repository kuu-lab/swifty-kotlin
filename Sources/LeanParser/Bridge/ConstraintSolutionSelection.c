#include "../BridgeSupport.h"

typedef uint32_t (*constraint_solution_candidate_fn)(void *, size_t);
typedef uint8_t (*constraint_solution_subtype_fn)(void *, uint32_t, uint32_t);
typedef void (*constraint_solution_emit_fn)(void *, uint8_t, size_t, uint32_t, uint32_t);

typedef struct {
    const uint64_t *input;
    size_t input_count;
    size_t row_count;
    void *state;
    constraint_solution_candidate_fn lower;
    constraint_solution_candidate_fn upper;
    constraint_solution_subtype_fn is_subtype;
    constraint_solution_emit_fn emit;
    bool valid;
} constraint_solution_callbacks;

extern lean_object *kswiftk_lean_constraint_solution_compute(
    size_t context, size_t row_count, uint32_t error_type, lean_object *world);

uint64_t kswiftk_lean_constraint_solution_read(size_t context, size_t index) {
    constraint_solution_callbacks *callbacks = (constraint_solution_callbacks *)context;
    if (index >= callbacks->input_count) {
        callbacks->valid = false;
        return 0;
    }
    return callbacks->input[index];
}

uint32_t kswiftk_lean_constraint_solution_lower(size_t context, size_t row) {
    constraint_solution_callbacks *callbacks = (constraint_solution_callbacks *)context;
    if (row >= callbacks->row_count) {
        callbacks->valid = false;
        return 0;
    }
    return callbacks->lower(callbacks->state, row);
}

uint32_t kswiftk_lean_constraint_solution_upper(size_t context, size_t row) {
    constraint_solution_callbacks *callbacks = (constraint_solution_callbacks *)context;
    if (row >= callbacks->row_count) {
        callbacks->valid = false;
        return 0;
    }
    return callbacks->upper(callbacks->state, row);
}

uint8_t kswiftk_lean_constraint_solution_is_subtype(size_t context, uint32_t lower, uint32_t upper) {
    constraint_solution_callbacks *callbacks = (constraint_solution_callbacks *)context;
    return callbacks->is_subtype(callbacks->state, lower, upper);
}

lean_object *kswiftk_lean_constraint_solution_emit(size_t context, uint8_t kind, size_t row,
                                                   uint32_t candidate, uint32_t other,
                                                   lean_object *world) {
    (void)world;
    constraint_solution_callbacks *callbacks = (constraint_solution_callbacks *)context;
    if (row >= callbacks->row_count || kind > 2) {
        callbacks->valid = false;
    } else {
        callbacks->emit(callbacks->state, kind, row, candidate, other);
    }
    return lean_io_result_mk_ok(lean_box(0));
}

int32_t kswiftk_lean_parser_select_constraint_solutions(
    const uint64_t *input, size_t input_count, size_t row_count, uint32_t error_type, void *state,
    constraint_solution_candidate_fn lower, constraint_solution_candidate_fn upper,
    constraint_solution_subtype_fn is_subtype, constraint_solution_emit_fn emit) {
    if (!kswiftk_lean_bridge_prepare_thread() || row_count > SIZE_MAX / 4 ||
        input_count != row_count * 4 || (input_count != 0 && input == NULL) ||
        state == NULL || lower == NULL || upper == NULL || is_subtype == NULL || emit == NULL) {
        return 0;
    }
    constraint_solution_callbacks callbacks = {
        .input = input,
        .input_count = input_count,
        .row_count = row_count,
        .state = state,
        .lower = lower,
        .upper = upper,
        .is_subtype = is_subtype,
        .emit = emit,
        .valid = true,
    };
    lean_object *result = kswiftk_lean_constraint_solution_compute(
        (size_t)&callbacks, row_count, error_type, lean_io_mk_world());
    bool ok = lean_io_result_is_ok(result) && lean_unbox(lean_io_result_get_value(result));
    lean_dec_ref(result);
    return ok && callbacks.valid ? 1 : 0;
}

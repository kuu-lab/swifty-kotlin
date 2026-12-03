#include "../BridgeSupport.h"

extern lean_object *kswiftk_lean_when_coverage_from_lists(lean_object *candidates, lean_object *covered,
                                                          uint8_t has_else, lean_object *world);

static lean_object *nat_list_from_uint64(const uint64_t *values, size_t count) {
    lean_object *list = lean_box(0);
    for (size_t index = count; index > 0; --index) {
        lean_object *cell = lean_alloc_ctor(1, 2, 0);
        lean_ctor_set(cell, 0, lean_uint64_to_nat(values[index - 1]));
        lean_ctor_set(cell, 1, list);
        list = cell;
    }
    return list;
}

int32_t kswiftk_lean_parser_when_coverage(const uint64_t *candidates, size_t candidate_count,
                                          const uint64_t *covered, size_t covered_count,
                                          uint8_t has_else) {
    if (!kswiftk_lean_bridge_prepare_thread() || (candidate_count != 0 && candidates == NULL)
        || (covered_count != 0 && covered == NULL)) {
        return -1;
    }
    lean_object *result = kswiftk_lean_when_coverage_from_lists(
        nat_list_from_uint64(candidates, candidate_count),
        nat_list_from_uint64(covered, covered_count),
        has_else,
        lean_io_mk_world()
    );
    if (!lean_io_result_is_ok(result)) {
        lean_dec_ref(result);
        return -1;
    }
    uint64_t exhaustive = lean_unbox_uint64(lean_io_result_get_value(result));
    lean_dec_ref(result);
    return exhaustive <= 1 ? (int32_t)exhaustive : -1;
}


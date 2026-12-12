#include "../BridgeSupport.h"

extern uint64_t kswiftk_lean_jvm_enum_entry_plan(uint64_t owner, uint64_t name, uint64_t body_owner,
                                                uint64_t body_name, uint64_t bound, uint64_t primary,
                                                lean_object *declared);
extern uint8_t kswiftk_lean_jvm_enum_entry_needs_default_arguments(lean_object *masks);

uint64_t kswiftk_lean_parser_jvm_enum_entry_plan(uint64_t owner, uint64_t name, uint64_t body_owner,
                                               uint64_t body_name, uint64_t bound, uint64_t primary,
                                               const uint64_t *declared, size_t count) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT64_MAX - 1;
    }
    lean_object *constructors = lean_mk_empty_array_with_capacity(lean_usize_to_nat(count));
    for (size_t i = 0; i < count; i++) {
        constructors = lean_array_push(constructors, lean_box_uint64(declared[i]));
    }
    return kswiftk_lean_jvm_enum_entry_plan(owner, name, body_owner, body_name, bound, primary, constructors);
}

uint8_t kswiftk_lean_parser_jvm_enum_entry_needs_default_arguments(const uint32_t *masks, size_t count) {
    if (!kswiftk_lean_bridge_prepare_thread()) {
        return UINT8_MAX;
    }
    lean_object *words = lean_mk_empty_array_with_capacity(lean_usize_to_nat(count));
    for (size_t i = 0; i < count; i++) {
        words = lean_array_push(words, lean_box_uint32(masks[i]));
    }
    return kswiftk_lean_jvm_enum_entry_needs_default_arguments(words);
}

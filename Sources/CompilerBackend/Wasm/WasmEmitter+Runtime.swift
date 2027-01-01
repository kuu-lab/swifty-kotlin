import Foundation
import CompilerCore
import RuntimeABI

enum WasmRuntimeHelpers {
    typealias L = WasmModuleContext.WasmLayout

    static let randomSeedBridge = "__kk_random_seed_entropy"
    static let wasiCloseBridge = "__kk_io_fs_close"
    static let wasiReadBridge = "__kk_io_fs_read"
    static let wasiWriteBridge = "__kk_io_fs_write"

    private static let tokenRegistrationKinds: [String: Int64] = [
        "__kk_kclass_register_metadata": 1,
        "__kk_kclass_register_object": 2,
        "__kk_kclass_register_companion": 5,
        "__kk_kclass_register_display_name": 6,
        "__kk_kclass_register_enclosing_metadata": 7,
        "__kk_kclass_register_single_annotation": 8,
        "__kk_kclass_register_annotation_factory": 9,
        "__kk_kclass_register_type_parameter": 10,
        "__kk_java_class_register_declared_method": 11,
        "__kk_java_class_register_declared_field": 12,
        "__kk_kcallable_register": 14,
        "__kk_kcallable_register_return_type": 15,
        "__kk_kcallable_register_annotation_factory": 16,
        // KFunction and KProperty modifier records own 19 and 20.
        "__kk_kcallable_set_visibility": 21,
    ]

    static let clockBridges: [String: (arity: Int, jsClock: WasmJSClockImport)] = [
        "__kk_time_source_monotonic_mark_now": (1, .monotonic),
        "__kk_time_mark_now_reading_nanos": (0, .monotonic),
        "kk_clock_system_now": (0, .instant),
        "__kk_system_currentTimeMillis": (0, .realtime),
        "__kk_system_getTimeMillis": (0, .realtime),
        "__kk_system_nanoTime": (0, .monotonic),
        "__kk_system_getTimeNanos": (0, .monotonic),
        "__kk_system_getTimeMicros": (0, .monotonic),
    ]

    static let instantAccessorOffsets = [
        "kk_instant_epoch_seconds": L.instantEpochSecondsOffset,
        "kk_instant_nano_of_second": L.instantNanoOfSecondOffset,
    ]

    private static let mutableListDispatch: [String: (slot: Int64, storage: String, missingThrowable: String?)] = [
        "__kk_mutable_list_set": (1, "__kk_wasm_mutable_list_set_storage", "__kk_throwable_new"),
        "__kk_mutable_list_add": (2, "__kk_wasm_mutable_list_add_storage", nil),
        "__kk_mutable_list_add_at": (3, "__kk_wasm_mutable_list_add_at_storage", "__kk_throwable_new"),
        "__kk_mutable_list_addAll_checked": (4, "__kk_wasm_mutable_list_add_all_storage", nil),
        "__kk_mutable_list_addAll_at": (5, "__kk_wasm_mutable_list_add_all_at_storage", "__kk_throwable_new"),
        "__kk_mutable_list_removeAt": (6, "__kk_wasm_mutable_list_remove_at_storage", "__kk_throwable_new"),
        "__kk_mutable_list_clear_checked": (8, "__kk_wasm_mutable_list_clear_storage", nil),
    ]

    private static let primArrayListDispatch: [String: (conversion: PrimArrayElemConv, view: Bool)] = [
        "__kk_intArray_toList": (.raw, false),
        "__kk_longArray_toList": (.raw, false),
        "__kk_shortArray_toList": (.raw, false),
        "__kk_byteArray_toList": (.raw, false),
        "__kk_charArray_toList": (.raw, false),
        "__kk_booleanArray_toList": (.raw, false),
        "__kk_uLongArray_toList": (.raw, false),
        "__kk_array_toList": (.raw, false),
        "__kk_uIntArray_toList": (.mask(0xFFFF_FFFF), false),
        "__kk_uIntArray_asList": (.mask(0xFFFF_FFFF), false),
        "__kk_uByteArray_toList": (.mask(0xFF), false),
        "__kk_uByteArray_asList": (.mask(0xFF), false),
        "__kk_uShortArray_toList": (.mask(0xFFFF), false),
        "__kk_uShortArray_asList": (.mask(0xFFFF), false),
        "__kk_doubleArray_toList": (.boxDouble, false),
        "__kk_doubleArray_asList": (.boxDouble, false),
        "__kk_floatArray_toList": (.boxFloat, false),
        "__kk_floatArray_asList": (.boxFloat, false),
        "__kk_intArray_asList": (.raw, true),
        "__kk_longArray_asList": (.raw, true),
        "__kk_shortArray_asList": (.raw, true),
        "__kk_byteArray_asList": (.raw, true),
        "__kk_charArray_asList": (.raw, true),
        "__kk_booleanArray_asList": (.raw, true),
        "__kk_uLongArray_asList": (.raw, true),
        "__kk_array_asList": (.raw, true),
    ]

    static let functionCalleeNames: Set<String> = Set([
        "$__kk_wasm_monotonic_now",
        "$__kk_wasm_clock_timestamp",
        "$__kk_wasm_alloc",
        "$__kk_wasm_string_slice_bytes",
        "$__kk_wasm_string_read_wtf8_scalar",
        "$__kk_wasm_string_utf16_cursor",
        "$__kk_wasm_string_utf16_step", "$__kk_wasm_string_utf16_matches",
        "$__kk_wasm_string_index_of_bytes", "$__kk_wasm_string_index_of_bytes_char",
        "$__kk_wasm_string_last_index_of_bytes",
        "$__kk_wasm_console_printable_string",
        "$__kk_wasm_copy_vtable",
        "$__kk_wasm_throwable_new",
        "$__kk_wasm_class_prefix",
        "__kk_hash_map_storage", "__kk_builder_map_freeze",
        "$__kk_wasm_is_assignable",
        "__kk_wasm_itable_lookup",
        "kk_object_new",
        "kk_non_cancellable_instance",
        "kk_array_new",
        "kk_array_new_checked",
        "kk_array_of",
        "kk_empty_array",
        "kk_array_of_nulls",
        "kk_vararg_spread_concat",
        "kk_array_get_inbounds",
        "kk_array_get",
        "kk_array_set",
        "kk_array_length",
        "kk_array_size",
        "kk_array_is_empty",
        "__kk_array_size",
        "__kk_kotlin_version_current",
        "__kk_intArray_size",
        "__kk_longArray_size",
        "__kk_shortArray_size",
        "__kk_byteArray_size",
        "__kk_charArray_size",
        "__kk_booleanArray_size",
        "__kk_doubleArray_size",
        "__kk_floatArray_size",
        "__kk_uByteArray_size",
        "__kk_uShortArray_size",
        "__kk_uIntArray_size",
        "__kk_uLongArray_size",
        "kk_any_to_string", "__kk_any_to_string_throwing",
        "kk_any_to_string_nullable",
        "kk_op_floor_div", "kk_op_lfloor_div",
        "kk_op_floor_mod", "kk_op_lfloor_mod",
        "kk_structural_eq",
        "kk_structural_ne",
        "__kk_structural_eq_throwing",
        "kk_nullable_primitive_eq",
        "kk_nullable_primitive_ne",
        "kk_tag_value_class_box",
        "kk_tag_value_class_box_with_payload",
        "kk_value_class_box_primitive",
        "kk_value_class_box",
        "kk_value_class_unbox",
        "kk_throwable_is_cancellation",
        "kk_object_type_id",
        "__kk_object_register_vtable_method",
        "kk_object_register_itable_method",
        "kk_object_register_itable_iface",
        "kk_op_is",
        "kk_op_cast",
        "kk_op_safe_cast",
        "kk_array_tag_type",
        "__kk_string_literal_from_utf8",
        "__kk_string_copy_into_chararray", "__kk_chararray_range_to_string", "__kk_chararray_concatToString",
        "__kk_println_raw",
        "__kk_print_raw",
        "__kk_printStderr",
        "$__kk_println_stderr",
        "__kk_console_stdout_close",
        "__kk_console_stderr_close",
        "kk_string_length",
        "__kk_string_struct_get_length",
        "kk_string_get",
        "__kk_string_concat_flat",
        "__kk_string_equals_flat",
        // List bridges (`RuntimeCollections.swift` equivalents). The box is an
        // object_new(3, typeID): slot2 = backing array (meta = capacity),
        // slot3 = element count, slot4 = flags (bit0 = read-only).
        "__kk_list_of",
        "__kk_array_list_of",
        "__kk_array_list_is_read_only", "__kk_builder_list_freeze",
        "__kk_list_size", "__kk_list_size_checked",
        "__kk_list_check_modification",
        "kk_list_subList",
        "__kk_wasm_list_modcount",
        "__kk_wasm_view_check",
        "__kk_list_get",
        "__kk_enum_entries_get",
        "__kk_mutable_list_add", "__kk_wasm_mutable_list_add_storage",
        "__kk_mutable_list_add_at", "__kk_wasm_mutable_list_add_at_storage",
        "__kk_mutable_list_set", "__kk_wasm_mutable_list_set_storage",
        "__kk_mutable_list_addAll_checked", "__kk_wasm_mutable_list_add_all_storage",
        "__kk_mutable_list_addAll_at", "__kk_wasm_mutable_list_add_all_at_storage",
        "__kk_mutable_list_removeAt", "__kk_wasm_mutable_list_remove_at_storage",
        "__kk_mutable_list_clear_checked", "__kk_wasm_mutable_list_clear_storage",
        "__kk_list_to_list",
        "__kk_intArray_toList", "__kk_longArray_toList",
        "__kk_shortArray_toList", "__kk_byteArray_toList",
        "__kk_charArray_toList", "__kk_booleanArray_toList",
        "__kk_uIntArray_toList", "__kk_uLongArray_toList",
        "__kk_doubleArray_toList", "__kk_floatArray_toList",
        "__kk_uByteArray_toList", "__kk_uShortArray_toList",
        "__kk_array_toList", "kk_array_toMutableList",
        "__kk_array_asList", "__kk_intArray_asList",
        "__kk_longArray_asList", "__kk_shortArray_asList",
        "__kk_byteArray_asList", "__kk_charArray_asList",
        "__kk_booleanArray_asList", "__kk_doubleArray_asList",
        "__kk_floatArray_asList", "__kk_uByteArray_asList",
        "__kk_uShortArray_asList", "__kk_uIntArray_asList",
        "__kk_uLongArray_asList",
        "__kk_wasm_prim_array_to_mutable_list",
        "__kk_chararray_copy_range",
        "kk_list_iterator",
        "__kk_set_iterator_checked",
        "__kk_list_iterator_checked",
        "__kk_list_listIterator_checked",
        "kk_list_iterator_hasNext",
        "kk_list_iterator_next",
        "__kk_wasm_elem_eq",
        "kk_any_member_hashCode",
        "kk_any_member_equals",
        "kk_any_member_to_string", "__kk_any_member_to_string_throwing",
        "__kk_wasm_identity_eq",
        "__kk_wasm_identity_hash",
        "__kk_wasm_obj_to_string",
        "__kk_wasm_elem_hash",
        "__kk_wasm_collection_hash",
        "__kk_wasm_contains_all",
        // Pair / Map.Entry boxes (`RuntimeArrayBasics.swift` equivalents):
        // slot2=first, slot3=second, slot4=mapRef, slot5=mapKey.
        "__kk_triple_new",
        "__kk_triple_first", "__kk_triple_second", "__kk_triple_third",
        "__kk_pair_new",
        "__kk_pair_first",
        "__kk_pair_second",
        // Set boxes share the list slot layout; Set.iterator maps to
        // `kk_list_iterator`.
        "__kk_set_of",
        "__kk_set_of_not_null",
        "__kk_set_of_not_null_single",
        "__kk_hash_set_of",
        "__kk_linked_hash_set_of",
        "__kk_hash_set_new_checked",
        "__kk_emptySet",
        "__kk_set_size",
        "__kk_set_contains",
        "__kk_set_is_empty",
        "__kk_mutable_set_add", "__kk_mutable_collection_add_throwing",
        "__kk_mutable_set_remove",
        "__kk_mutable_set_clear",
        // Map boxes: `{keys@16, values@24, count@32, flags@40}`.
        "__kk_map_of",
        "__kk_hash_map_of",
        "__kk_linked_hash_map_of",
        "__kk_map_of_pairs",
        "__kk_hash_map_of_pairs",
        "__kk_linked_hash_map_of_pairs",
        "__kk_emptyMap",
        "__kk_map_size",
        "__kk_map_size_checked",
        "__kk_map_is_empty",
        "__kk_map_get",
        "__kk_map_contains_key",
        "__kk_map_contains_value",
        "__kk_map_keys", "__kk_map_keys_checked",
        "__kk_map_values", "__kk_map_values_checked",
        "__kk_map_entries", "__kk_map_entries_checked",
        "__kk_mutable_map_put", "__kk_wasm_mutable_map_put_storage",
        "__kk_mutable_map_remove",
        "__kk_mutable_map_clear",
        "__kk_mutable_map_entry_setValue",
        "__kk_map_iterator",
        "__kk_map_iterator_hasNext",
        "__kk_map_iterator_next",
        "__kk_mutable_map_iterator",
        "__kk_mutable_map_iterator_hasNext",
        "__kk_mutable_map_iterator_next",
        "__kk_wasm_map_entry",
        "__kk_map_freeze",
        "__kk_set_freeze",
        "__kk_builder_set_freeze",
        "__kk_wasm_map_index_of",
        "__kk_mutable_map_putAll",
        "__kk_map_set_access_order",
        "$__kk_wasm_token_record_get",
        "$__kk_wasm_token_record",
        "$__kk_wasm_reglist_add",
        "__kk_kclass_create",
        "__kk_kclass_create_array",
        "kk_typeof",
        "__kk_ktype_create",
        "__kk_ktypeprojection_create",
        "__kk_ktypeparameter_create",
        "__kk_ktypeparameter_set_upper_bounds",
        "__kk_ktype_with_nullability",
        "__kk_kparameter_create_typed",
        "__kk_kparameter_set_type",
        "__kk_kparameter_get_type",
        "__kk_kparameter_set_array_component",
        "__kk_kproperty_stub_create",
        "__kk_kfunction_create",
        "kk_callable_ref_tag_kfunction",
        "__kk_kconstructor_create",
        "__kk_kconstructor_set_jvm_visibility",
        "__kk_kconstructor_set_parameter_type",
        "__kk_kclass_register_metadata",
        "__kk_kclass_register_type_parameter",
        "__kk_kclass_register_display_name",
        "__kk_kclass_register_cast_name",
        "$__kk_wasm_registered_cast_name",
        "$__kk_wasm_cast_qualified_name",
        "__kk_kclass_register_enclosing_metadata",
        "__kk_kclass_register_single_annotation",
        "__kk_kclass_register_object",
        "__kk_kclass_register_nested_class",
        "__kk_kclass_register_sealed_subclass",
        "__kk_kclass_register_companion",
        "__kk_kclass_register_annotation_factory",
        "__kk_kclass_register_member",
        "__kk_kclass_register_member_extension",
        "__kk_java_class_register_declared_method",
        "__kk_java_class_register_declared_field",
        "__kk_kcallable_register",
        "__kk_kcallable_register_return_type",
        "__kk_kcallable_register_annotation_factory",
        "__kk_kcallable_set_visibility",
        "kk_enum_box_ordinal",
        "__kk_enum_register_values",
        "__kk_enum_values_for_token",
        "__kk_enum_make_values_array",
        "__kk_enum_make_entries_list_cached",
        "kk_enum_valueOf_throw",
        "__kk_kproperty_stub_create_local",
        "__kk_kproperty_stub_create_member",
        "kk_object_register_any_to_string",
        "kk_object_register_equals_override",
        "kk_object_register_hashcode_override",
        "kk_value_class_register_any_to_string",
        "kk_runtime_register_data_class",
        "kk_runtime_register_data_class_fields",
        "kk_array_set_typed",
        "kk_bitwise_and", "kk_bitwise_or", "kk_bitwise_xor",
        "kk_any_hashCode",
        "__kk_any_hashCode_throwing",
        "__kk_string_builder_new_from_string_flat",
        "__kk_string_builder_append_obj",
        "__kk_string_builder_toString",
        "kk_lazy_new",
        "kk_lazy_get_value",
        "kk_lazy_of",
        "kk_lazy_is_initialized",
        "kk_runtime_result_success",
        "kk_runtime_result_failure",
        "kk_runtime_result_is_success",
        "kk_runtime_result_is_failure",
        "kk_runtime_result_value_or_null",
        "kk_runtime_result_exception_or_null",
        "kk_runtime_result_get_or_throw",
        "kk_runtime_result_get_or_default",
        "kk_runtime_result_equals",
        "kk_runtime_result_run_catching",
        "kk_iterator_hasNext",
        "kk_iterator_next",
        // Range/progression boxes `{first@16, last@24, step@32}` plus
        // the compiler-lowered for-in iterator `{cur@16, last@24, step@32}`
        // (RuntimeRangeAndDispatch.swift equivalents).
        "__kk_op_rangeTo",
        "__kk_long_rangeTo",
        "__kk_char_rangeTo",
        "__kk_double_rangeTo", "__kk_double_rangeUntil",
        "__kk_float_rangeTo", "__kk_float_rangeUntil",
        "__kk_double_range_start", "__kk_double_range_endInclusive",
        "__kk_float_range_start", "__kk_float_range_endInclusive",
        "__kk_double_range_contains", "__kk_float_range_contains",
        "__kk_double_range_isEmpty", "__kk_float_range_isEmpty",
        "__kk_double_range_lessThanOrEquals", "__kk_float_range_lessThanOrEquals",
        "__kk_floating_range_endpoint_or_null", "__kk_floating_range_contains_or_null",
        "__kk_floating_range_isEmpty_or_null", "__kk_floating_range_lessThanOrEquals_or_null",
        "__kk_uint_rangeTo",
        "__kk_ulong_rangeTo",
        "__kk_op_rangeUntil",
        "__kk_long_rangeUntil",
        "__kk_char_rangeUntil",
        "__kk_uint_rangeUntil",
        "__kk_op_ulong_rangeUntil",
        "__kk_op_downTo",
        "__kk_uint_downTo",
        "__kk_ulong_downTo",
        "__kk_op_step",
        "__kk_char_range_step",
        "__kk_uint_step",
        "__kk_ulong_step",
        "__kk_int_progression_fromClosedRange",
        "__kk_long_progression_fromClosedRange",
        "__kk_char_progression_fromClosedRange",
        "__kk_uint_progression_fromClosedRange",
        "__kk_ulong_progression_fromClosedRange",
        "__kk_int_range_induction_le",
        "__kk_int_range_induction_add",
        "__kk_range_first",
        "__kk_range_last",
        "__kk_range_step",
        "__kk_long_range_step",
        "__kk_uint_range_step",
        "__kk_ulong_range_step",
        "__kk_range_for_in_iterator",
        "__kk_range_for_in_hasNext",
        "__kk_range_for_in_next",
        "__kk_uint_range_iterator",
        "__kk_uint_range_hasNext",
        "__kk_uint_range_next",
        "__kk_ulong_range_iterator",
        "__kk_ulong_range_hasNext",
        "__kk_ulong_range_next",
        "__kk_range_to_list",
        "__kk_range_count",
        "__kk_range_endExclusive",
        "__kk_range_isEmpty",
        "__kk_range_sum",
        "__kk_range_reversed",
        "__kk_int_range_box_or_null",
        "__kk_range_contains",
        "__kk_list_first",
        "__kk_list_last",
        "__kk_list_is_empty",
        "__kk_string_joinToString",
        "kk_function_value_fn_ptr", "kk_function_value_closure_raw",
        "kk_function_value_tag_arity",
        "__kk_function_set_description", "__kk_function_copy_description",
        "__kk_function_value_set_forwarded_identity",
        "__kk_function_set_enclosing_class",
        "kk_iterable_iterator", "__kk_collection_size", "__kk_collection_size_checked",
        "kk_string_from_flat", "kk_string_to_flat",
        "kk_op_notnull", "kk_op_notnull_msg", "kk_op_elvis",
        // Numeric carriers and their shared erased operations.
        "__kk_wasm_box_byte", "__kk_wasm_box_short", "__kk_wasm_box_uint",
        "__kk_wasm_box_ubyte", "__kk_wasm_box_ushort",
        "__kk_wasm_unbox_int", "__kk_wasm_narrow_kind", "__kk_wasm_scalar_kind",
        "__kk_wasm_box_int", "__kk_wasm_box_bool", "__kk_wasm_box_char", "__kk_wasm_box_unit",
        "__kk_wasm_unbox_bool", "__kk_wasm_unbox_char",
        "__kk_wasm_box_long", "__kk_wasm_box_ulong",
        "__kk_wasm_box_long_nullable", "__kk_wasm_box_ulong_nullable",
        "__kk_wasm_box_long_raw", "__kk_wasm_box_ulong_raw",
        "__kk_wasm_box_float_raw", "__kk_wasm_box_double_raw",
        "__kk_wasm_box_double", "__kk_wasm_box_double_nullable",
        "__kk_wasm_box_long_sentinel", "__kk_wasm_box_ulong_sentinel",
        "__kk_wasm_box_float",
        "__kk_wasm_unbox_double", "__kk_wasm_unbox_long",
        "__kk_wasm_unbox_ulong", "__kk_wasm_unbox_float",
        "__kk_double_to_int", "__kk_double_to_long",
        "__kk_float_roundToInt", "__kk_float_roundToLong",
        "__kk_double_roundToInt", "__kk_double_roundToLong",
        "__kk_float_to_int", "__kk_float_to_long",
        "kk_int_to_double", "kk_int_to_double_bits", "kk_long_to_double",
        "kk_int_to_float", "kk_int_to_float_bits", "kk_long_to_float",
        "kk_double_to_float",
        "kk_float_to_double", "__kk_float_to_double_bits",
        "kk_double_to_bits", "kk_bits_to_double",
        "__kk_math_fma_float",
        "__kk_math_hypot",
        "__kk_math_nextTowards", "__kk_math_nextTowards_float",
        "__kk_math_scalb", "__kk_math_scalb_float",
        "__kk_math_ceil", "__kk_math_floor", "__kk_math_round", "__kk_math_truncate",
        "__kk_double_ulp", "__kk_float_ulp",
        "__kk_double_toBits", "__kk_double_toRawBits", "__kk_double_fromBits",
        "kk_float_to_bits", "kk_bits_to_float", "__kk_float_fromBits",
        "__kk_float_toBits", "__kk_float_toRawBits",
        "__kk_math_IEEErem",
        "kk_double_equals", "kk_float_equals",
        "kk_nullable_double_equals", "kk_nullable_float_equals",
        "__kk_wasm_expand", "__kk_wasm_cmp_decimal", "__kk_wasm_round_copy",
        "__kk_wasm_fp_format", "__kk_wasm_render_decimal",
        "__kk_wasm_format_double", "__kk_wasm_format_float",
        // UTF-16 surrogate handling is a later milestone). `$default`
        // forwarder arities append a mask argument the bodies ignore.
        "__kk_wasm_string_upper", "__kk_wasm_string_lower",
        "__kk_wasm_string_substring", "__kk_wasm_string_substring_to",
        "__kk_wasm_string_repeat", "__kk_wasm_string_trim",
        "__kk_wasm_string_trim_start", "__kk_wasm_string_trim_end",
        "__kk_wasm_string_index_of", "__kk_wasm_string_index_of_char",
        "__kk_wasm_string_last_index_of", "__kk_wasm_string_last_index_of_char",
        "__kk_wasm_string_last_index_of_nostart",
        "__kk_wasm_string_last_index_of_char_nostart",
        "__kk_wasm_string_contains", "__kk_wasm_string_contains_ic",
        "__kk_wasm_string_contains_char", "__kk_wasm_string_contains_char_ic",
        "__kk_wasm_string_starts_with", "__kk_wasm_string_starts_with_at",
        "__kk_wasm_string_starts_with_char",
        "__kk_wasm_string_ends_with", "__kk_wasm_string_ends_with_char",
        "__kk_wasm_string_replace", "__kk_wasm_string_replace_char",
        "__kk_wasm_string_replace_first", "__kk_wasm_string_replace_first_char",
        "__kk_wasm_string_split",
        "__kk_wasm_string_capitalize", "__kk_wasm_string_decapitalize",
        "__kk_wasm_string_is_empty", "__kk_wasm_string_is_not_empty",
        "__kk_wasm_string_is_blank", "__kk_wasm_string_is_not_blank",
        "__kk_wasm_string_reversed",
        "__kk_wasm_char_upper", "__kk_wasm_char_lower",
        "__kk_wasm_char_upper_str", "__kk_wasm_char_lower_str",
        "__kk_string_get_flat", "kk_string_lowercase", "kk_string_uppercase",
        "__kk_string_split", "__kk_string_split_limit",
        "__kk_char_uppercase_string", "__kk_char_lowercase_string",
        "__kk_char_titlecase_string",
        "__kk_char_uppercase_code", "__kk_char_lowercase_code",
        "__kk_char_titlecase_code",
        "__kk_char_digit_value",
        "__kk_char_unicode_category", "__kk_char_is_uppercase", "__kk_char_is_lowercase",
        "__kk_wasm_compare_values",
        "__kk_wasm_invoke_comparator",
        "__kk_compare_with_comparator",
        "__kk_comparable_compareTo", "kk_comparable_compareTo",
        "kk_compare_any",
        "compareNullable", "compareValues", "compareValuesUnchecked",
        "__kk_wasm_natural_order", "__kk_wasm_reverse_order",
        "naturalOrder", "reverseOrder",
        "__kk_wasm_comparator_natural", "__kk_wasm_comparator_desc",
        "__kk_wasm_stable_sort_with", "stableSortWith",
        "__kk_wasm_stable_sort_by_selector", "stableSortBySelector",
        "__kk_wasm_stable_sort_by_comparison", "stableSortByComparison",
        "__kk_wasm_prim_array_sort", "stableSortImpl",
        "__kk_wasm_min_of", "minOf", "__kk_wasm_max_of", "maxOf",
        "__kk_wasm_indexed_value_new",
        "__kk_wasm_iterable_to_mutable_list", "toMutableList",
        "__kk_wasm_iterable_to_mutable_set",
        "__kk_wasm_iterable_to_hash_set", "__kk_wasm_iterable_to_set",
        "__kk_wasm_iterable_take", "__kk_wasm_iterable_drop",
        "__kk_wasm_iterable_reversed", "__kk_wasm_iterable_distinct",
        "__kk_wasm_iterable_flatten", "__kk_wasm_iterable_filter_not_null",
        "__kk_wasm_iterable_zip_with_next", "__kk_list_zipWithNext",
        "__kk_wasm_iterable_with_index", "__kk_wasm_iterable_unzip",
        "__kk_wasm_iterable_chunked", "__kk_list_chunked",
        "__kk_wasm_iterable_zip", "__kk_list_zip",
        "__kk_wasm_iterable_sorted", "__kk_wasm_iterable_sorted_desc",
        "__kk_wasm_iterable_sorted_with",
        "__kk_wasm_iterable_sorted_by", "__kk_wasm_iterable_sorted_by_desc",
        "__kk_wasm_iterable_sum_int", "__kk_wasm_iterable_sum_fp",
        "__kk_wasm_iterable_sum_float",
        "__kk_wasm_iterable_min", "__kk_wasm_iterable_max",
        "__kk_wasm_iterable_min_or_null", "__kk_wasm_iterable_max_or_null",
        "__kk_wasm_iterable_sum_int32",
        "__kk_wasm_iterable_count",
        "__kk_wasm_iterable_first", "__kk_wasm_iterable_first_or_null",
        "__kk_wasm_iterable_last", "__kk_wasm_iterable_last_or_null",
        "__kk_wasm_iterable_single", "__kk_wasm_iterable_single_or_null",
        "__kk_wasm_iterable_element_at", "__kk_wasm_iterable_element_at_or_null",
        "__kk_wasm_prim_array_sum_int", "__kk_wasm_prim_array_sum_fp",
        "__kk_wasm_prim_array_sum_float",
        "__kk_wasm_int_array_sorted", "__kk_wasm_int_array_sorted_desc",
        "__kk_wasm_println_int", "__kk_wasm_print_int",
        "__kk_println_any", "__kk_print_any", "__kk_wasm_println_empty",
        "__kk_wasm_noop",
        "__kk_wasm_list_to_string", "__kk_wasm_map_to_string",
        "__kk_wasm_pair_to_string", "__kk_wasm_entry_to_string",
        "__kk_wasm_range_to_string", "__kk_wasm_indexed_value_to_string",
        "__kk_wasm_triple_to_string",
        "__kk_wasm_char_to_string", "__kk_wasm_array_identity_to_string",
        "__kk_math_sqrt",
        "__kk_wasm_string_to_int", "__kk_wasm_string_to_long",
        "__kk_wasm_string_to_int_or_null", "__kk_wasm_string_to_long_or_null",
        "__kk_wasm_string_to_boolean",
        "__kk_wasm_string_to_double", "__kk_wasm_string_to_float",
        "__kk_wasm_string_to_double_or_null",
        "__kk_wasm_string_to_float_or_null",
        "__kk_wasm_string_substring_after",
        "__kk_wasm_string_substring_before",
        "__kk_wasm_string_substring_after_last",
        "__kk_wasm_string_substring_before_last",
        "__kk_wasm_string_substring_after_char",
        "__kk_wasm_string_substring_before_char",
        "__kk_wasm_string_substring_after_last_char",
        "__kk_wasm_string_substring_before_last_char",
        "__kk_wasm_string_remove_prefix", "__kk_wasm_string_remove_suffix",
        "__kk_wasm_string_pad_start", "__kk_wasm_string_pad_end",
        "__kk_wasm_string_lines",
        "__kk_wasm_join_to_string_full",
        "__kk_string_toInt_flat", "__kk_string_toIntOrNull_flat",
        "__kk_string_toLong_flat", "__kk_string_toLongOrNull_flat",
        "__kk_string_toDouble", "__kk_string_toDoubleOrNull",
        "__kk_string_toFloat", "__kk_string_toFloatOrNull",
        "__kk_string_toDouble_flat", "__kk_string_toDoubleOrNull_flat",
        "__kk_string_toFloat_flat", "__kk_string_toFloatOrNull_flat",
        "__kk_wasm_decimal_parse_exact",
        "__kk_wasm_error", "__kk_wasm_todo",
    ]).union(RuntimeFunctionInvocation.all.filter(\.supportsWasm).flatMap { [$0.spec.name, $0.factory.name] })

    // Charset is an ordinary source object. Only its private bridge uses
    // the Int tags (RuntimeStringEncoding.CharsetTag) and canonical names.
    private static let charsetNames: [(bridge: String, name: String)] = [
        ("__kk_charset_utf_8", "UTF-8"),
        ("__kk_charset_iso_8859_1", "ISO-8859-1"),
        ("__kk_charset_us_ascii", "US-ASCII"),
        ("__kk_charset_utf_16", "UTF-16"),
        ("__kk_charset_utf_16be", "UTF-16BE"),
        ("__kk_charset_utf_16le", "UTF-16LE"),
        ("__kk_charset_utf_32", "UTF-32"),
        ("__kk_charset_utf_32be", "UTF-32BE"),
        ("__kk_charset_utf_32le", "UTF-32LE"),
    ]

    private static let charsetTags = Dictionary(uniqueKeysWithValues:
        charsetNames.enumerated().map { ($0.element.bridge, $0.offset) }
    )

    private static let fixedArityHelpers: [String: Int] = [
        "__kk_emptyList": 0,
        "__kk_array_list_new_checked": 1,
        "__kk_collection_isEmpty_checked": 1,
        "__kk_wasm_list_effective_read_only": 1,
        "__kk_list_listIterator": 1,
        "kk_list_iterator_hasPrevious": 1,
        "kk_list_iterator_previous": 1,
        "kk_list_iterator_nextIndex": 1,
        "kk_list_iterator_previousIndex": 1,
        "__kk_list_index_of": 2,
        "__kk_list_lastIndexOf": 2,
        "__kk_list_last_index_of": 2,
        "__kk_throwable_captureStackTrace": 1,
        "__kk_array_copyOf": 1,
        "__kk_wasm_prim_array_copy": 1,
        "__kk_array_new_same_component": 2,
        "__kk_type_register_super": 2,
        "__kk_type_register_iface": 2,
        "kk_array_op_cast": 3,
        "kk_array_op_safe_cast": 3,
        "__kk_array_component_type": 2,
        "__kk_array_component_element": 1,
        "__kk_array_tag_component": 2,
        "__kk_ktype_component_descriptor": 1,
        "$__kk_wasm_array_component_assignable": 2,
        "$__kk_wasm_ktype_component": 2,
        "$__kk_wasm_trunc_remainder": 2,
        "__kk_uuid_fromLongs": 2,
        "__kk_uuid_lexicalOrder": 0,
        "__kk_wasm_uuid_compare": 2,
        "__kk_ktypeprojection_create_checked": 2,
        "__kk_kcallable_set_visibility": 2,
        "__kk_kcallable_is_runtime": 1,
        "__kk_kcallable_get_name": 1,
        "__kk_string_codePointCount": 1,
        "__kk_system_exitProcess": 1,
        "__kk_wasm_prim_array_sum_uint": 1,
        "__kk_string_codePointCount_from": 2,
        "__kk_string_firstOrNull_flat": 1,
        "__kk_string_lastOrNull_flat": 1,
        "__kk_string_singleOrNull_flat": 1,
        "__kk_string_codePointCount_range": 3,
        "__kk_wasm_prim_array_sum_long": 1,
        "__kk_string_writer_new_default": 0,
        "__kk_string_writer_new": 1,
        "__kk_string_writer_to_string": 1,
        "__kk_buffered_writer_write": 2,
        "__kk_buffered_writer_write_range": 4,
        "__kk_buffered_writer_flush": 1,
        "__kk_buffered_writer_close_throwing": 1,
        "__kk_string_toIntOrNull": 1,
        "__kk_string_first_flat": 1,
        "__kk_string_last_flat": 1,
        "__kk_string_single_flat": 1,
        "__kk_wasm_int_array_min_or_null": 1,
        "__kk_wasm_int_array_max_or_null": 1,
        "__kk_wasm_long_array_min_or_null": 1,
        "__kk_wasm_long_array_max_or_null": 1,
        "kk_job_key": 0,
        "kk_job_key_get": 1,
        "__kk_mutex_create": 0,
        "__kk_mutex_isLocked": 1,
        "__kk_mutex_holdsLock": 2,
        "__kk_mutex_tryLock": 1,
        "__kk_mutex_tryLock_owner": 2,
        "kk_mutex_unlock": 1,
        "__kk_mutex_unlock_owner": 2,
        "__kk_thread_local_new": 0,
        "__kk_thread_local_has_value": 1,
        "__kk_thread_local_value": 1,
        "__kk_thread_local_store": 2,
        "__kk_thread_local_remove": 1,
        "__kk_wasm_prim_array_sum_ubyte": 1,
        "__kk_wasm_prim_array_sum_ushort": 1,
        "kk_native_byteArray_getFloatAt": 2,
        "kk_native_byteArray_setFloatAt": 3,
        "kk_native_byteArray_getDoubleAt": 2,
        "kk_native_byteArray_setDoubleAt": 3,
        "kk_native_byteArray_getByteAt": 2,
        "kk_native_byteArray_setByteAt": 3,
        "kk_native_byteArray_getShortAt": 2,
        "kk_native_byteArray_setShortAt": 3,
        "kk_native_byteArray_getIntAt": 2,
        "kk_native_byteArray_setIntAt": 3,
        "kk_native_byteArray_getLongAt": 2,
        "kk_native_byteArray_setLongAt": 3,
        "kk_native_byteArray_getUByteAt": 2,
        "kk_native_byteArray_setUByteAt": 3,
        "kk_native_byteArray_getUShortAt": 2,
        "kk_native_byteArray_setUShortAt": 3,
        "kk_native_byteArray_getUIntAt": 2,
        "kk_native_byteArray_setUIntAt": 3,
        "kk_native_byteArray_getULongAt": 2,
        "kk_native_byteArray_setULongAt": 3,
        "kk_native_byteArray_getCharAt": 2,
        "kk_native_byteArray_setCharAt": 3,
        "__kk_immutable_blob_of": 2,
        "__kk_ktypeprojection_star": 0,
        "kk_primitive_identity": 1,
        "__kk_semaphore_create": 1,
        "__kk_semaphore_availablePermits": 1,
        "__kk_job_is_runtime": 1,
        "__kk_semaphore_tryAcquire": 1,
        "kk_semaphore_release": 1,
        "__kk_bytearray_output_stream_new_default": 0,
        "__kk_bytearray_output_stream_new": 1,
        "__kk_bytearray_output_stream_to_byte_array": 1,
        "__kk_bytearray_output_stream_to_string": 1,
        "__kk_bytearray_output_stream_reset": 1,
        "__kk_bytearray_output_stream_size": 1,
        "__kk_output_stream_write_byte": 2,
        "__kk_output_stream_write_bytes": 2,
        "__kk_output_stream_write_range": 4,
        "__kk_output_stream_flush": 1,
        "__kk_output_stream_close_throwing": 1,
        "$__kk_wasm_byte_output_reserve": 2,
        "kk_list_to_string": 1,
        "__kk_array_store_exception_new": 0,
        "__kk_array_store_exception_new_message": 1,
        "__kk_jdbc_sql_exception_new": 0,
        "__kk_jdbc_sql_exception_new_message": 1,
        "__kk_character_coding_exception_new": 0,
        "__kk_character_coding_exception_new_message": 1,
        "__kk_throwable_message": 1,
        "__kkThrowableMessage": 1,
        "__kk_throwable_cause": 1,
        "__kkThrowableCause": 1,
        "kk_char_toDouble": 1,
        "kk_min_float": 2, "kk_max_float": 2,
        "kk_min_double": 2, "kk_max_double": 2,
        "kk_char_code": 1,
        "__kk_char_numeric_value": 1,
        "__kk_ktypeprojection_get_variance": 1,
        "__kk_ktype_is_runtime": 1,
        "__kk_bytearrayinputstream_new": 1,
        "__kk_bytearray_inputStream": 1,
        "__kk_bytearray_inputStream_range": 3,
        "__kk_input_stream_read": 1,
        "__kk_input_stream_available_throwing": 1,
        "__kk_input_stream_skip": 2,
        "__kk_input_stream_read_bytes": 2,
        "__kk_input_stream_read_range": 4,
        "__kk_input_stream_readAllBytes": 1,
        "__kk_input_stream_mark": 2,
        "__kk_input_stream_reset": 1,
        "__kk_input_stream_mark_supported": 1,
        "__kk_input_stream_close_throwing": 1,
        "kk_char_toDoubleOrNull": 1,
        "kk_string_compareTo_flat": 2,
        "__kk_string_search_flat": 4,
        "__kk_string_toByteArray_flat": 1,
        "__kk_string_encodeToByteArray_flat": 1,
        "__kk_string_toByteArray_charset_flat": 2,
        "__kk_string_encodeToByteArray_range_flat": 3,
        "__kk_builder_list_new": 1,
        "__kk_reader_read": 2,
        "__kk_reader_read_range": 4,
        "__kk_string_encodeToByteArray_charset_flat": 2,
        "__kk_identity": 1,
        "__kk_string_compareTo_member": 2,
        "__kk_string_intern": 1,
        "__kk_charset_name": 1,
        "__kk_byteArray_toKString": 4,
        "kk_instant_from_epoch_seconds": 2,
        "kk_instant_from_epoch_millis": 1,
        "kk_instant_compare": 2,
        "kk_instant_until": 2,
        "kk_instant_plus_duration": 2,
        "kk_instant_minus_duration": 2,
        "kk_instant_is_distant_past": 1,
        "kk_instant_is_distant_future": 1,
        "kk_atomic_ref_array_of": 1,
        "kk_atomic_ref_array_new": 1,
        "kk_atomic_ref_array_size": 1,
        "kk_atomic_ref_array_loadAt": 2,
        "kk_atomic_ref_array_storeAt": 3,
        "kk_atomic_ref_array_exchangeAt": 3,
        "kk_atomic_long_array_create": 1,
        "kk_atomic_long_array_size": 1,
        "__kk_atomic_long_array_load": 2,
        "__kk_atomic_long_array_store": 3,
        "__kk_atomic_long_array_exchange": 3,
        "__kk_atomic_long_array_compareAndExchange": 4,
        "__kk_atomic_long_array_fetchAndAdd": 3,
        "__kk_atomic_long_array_addAndFetch": 3,
        "kk_atomic_int_array_create": 1,
        "kk_atomic_int_array_size": 1,
        "__kk_atomic_int_array_load": 2,
        "__kk_atomic_int_array_store": 3,
        "__kk_atomic_int_array_exchange": 3,
        "__kk_atomic_int_array_compareAndExchange": 4,
        "__kk_atomic_int_array_fetchAndAdd": 3,
        "__kk_atomic_int_array_addAndFetch": 3,
        "__kk_bytearray_decodeToString": 1,
        "__kk_bytearray_decodeToString_range": 3,
        "__kk_bytearray_decodeToString_range_throw": 4,
        "kk_native_identityHashCode": 1,
        "__kk_bytearray_decodeToString_charset": 2,
        "__kk_ktypeprojection_get_type": 1,
        "__kk_wasm_char_title": 1,
        "kk_char_toIntOrNull": 1,
        "kk_char_compareTo": 2,
        "__kk_auto_closeable_create": 2,
        "__kk_closeable_create": 2,
        "$__kk_wasm_factory_close": 1,
        "kk_list_is_empty": 1,
        "__kk_kclass_nested_classes": 1,
        "__kk_kclass_sealed_subclasses": 1,
        "__kk_kclass_companion_object": 1,
        "__kk_debugging_is_thread_state_runnable": 0,
        "__kk_debugging_force_checked_shutdown_get": 0,
        "__kk_debugging_force_checked_shutdown_set": 1,
        "__kk_wasm_int_array_first_or_null": 1,
        "__kk_wasm_int_array_last_or_null": 1,
        "__kk_wasm_int_array_single_or_null": 1,
        "__kk_wasm_long_array_first_or_null": 1,
        "__kk_wasm_long_array_last_or_null": 1,
        "__kk_wasm_long_array_single_or_null": 1,
        "__kk_singleton_list_of": 1,
        "__kk_assertions_enabled": 0,
        "kk_assertions_set_enabled": 1,
        "__kk_kclass_create_array": 3,
        "__kk_kclass_isInstance": 2,
        "__kk_kclass_is_runtime": 1,
        "__kk_kclass_object_instance": 1,
        "__kk_enum_entries_from_array": 1,
    ].merging(charsetTags.mapValues { _ in 0 }) { _, new in new }
        .merging(atomicScalars.mapValues { $0.operation.arity }) { _, new in new }

    static func isEmittedHelperName(_ name: String) -> Bool {
        fixedArityHelpers[name] != nil || kclassMetadataFlagMasks[name] != nil
            || kfunctionModifierFlagMasks[name] != nil || name == "kk_callable_ref_tag_kproperty"
            || functionCalleeNames.contains(name) || clockBridges[name] != nil
            || name == randomSeedBridge || name == wasiCloseBridge || name == wasiReadBridge || name == wasiWriteBridge
            || noOpRuntimeCallees.contains(name)
            || channelResultHelperArities[name] != nil
            || instantAccessorOffsets[name] != nil
            || ktypeParameterNameGetters.contains(name)
            || kparameterMetadataGetters.contains(name)
            || throwableHelperKind(for: name) != nil
            || name.hasPrefix(hashMapMemberPrefix)
    }

    static func isEmittedHelperName(_ name: String, argumentCount: Int) -> Bool {
        if let arity = channelResultHelperArities[name] { return argumentCount == arity }
        if kclassMetadataFlagMasks[name] != nil { return argumentCount == 1 }
        if let arity = fixedArityHelpers[name] { return argumentCount == arity }
        if let bridge = clockBridges[name] { return argumentCount == bridge.arity }
        if name == randomSeedBridge { return argumentCount == 0 }
        if ktypeParameterNameGetters.contains(name) { return argumentCount == 1 }
        if name == "__kk_ktypeparameter_set_upper_bounds" { return argumentCount == 2 }
        if kfunctionModifierFlagMasks[name] != nil { return argumentCount == 1 }
        if name == "kk_callable_ref_tag_kfunction" { return argumentCount == 5 }
        if name == "kk_callable_ref_tag_kproperty" { return argumentCount == 4 }
        if kparameterMetadataGetters.contains(name) { return argumentCount == 1 }
        if instantAccessorOffsets[name] != nil { return argumentCount == 1 }
        return isEmittedHelperName(name)
    }

    static func emitCharsetNameBody(_ code: inout WasmCode, ctx: WasmModuleContext) {
        for (tag, charset) in charsetNames.enumerated() {
            code.localGet(0)
            code.i64Const(Int64(tag))
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            emitLiteralString(&code, ctx: ctx, charset.name)
            code.op(WasmOpcode.return)
            code.end()
        }
        // Native rejects invalid private tags rather than returning null.
        code.op(WasmOpcode.unreachable)
    }

    private static let iterCollectModes: [String: IterCollectMode] = [
        "__kk_wasm_iterable_to_mutable_list": .toMutableList,
        "toMutableList": .toMutableList,
        "__kk_wasm_iterable_to_mutable_set": .toMutableSet,
        "__kk_wasm_iterable_to_hash_set": .toHashSet,
        "__kk_wasm_iterable_to_set": .toSet,
        "__kk_wasm_iterable_take": .take,
        "__kk_wasm_iterable_drop": .drop,
        "__kk_wasm_iterable_reversed": .reversed,
        "__kk_wasm_iterable_distinct": .distinct,
        "__kk_wasm_iterable_flatten": .flatten,
        "__kk_wasm_iterable_filter_not_null": .filterNotNull,
        "__kk_wasm_iterable_zip_with_next": .zipWithNext,
        "__kk_list_zipWithNext": .zipWithNext,
        "__kk_wasm_iterable_with_index": .withIndex,
        "__kk_wasm_iterable_unzip": .unzip,
        "__kk_wasm_iterable_chunked": .chunked,
        "__kk_list_chunked": .chunked,
        "__kk_wasm_iterable_zip": .zip,
        "__kk_list_zip": .zip,
        "__kk_wasm_iterable_sorted": .sorted,
        "__kk_wasm_iterable_sorted_desc": .sortedDesc,
        "__kk_wasm_iterable_sorted_with": .sortedWith,
        "__kk_wasm_iterable_sorted_by": .sortedBy,
        "__kk_wasm_iterable_sorted_by_desc": .sortedByDesc,
    ]

    private static let iterScalarModes: [String: IterScalarMode] = [
        "__kk_wasm_iterable_sum_int": .sumInt,
        "__kk_wasm_iterable_sum_fp": .sumFp,
        "__kk_wasm_iterable_min": .min,
        "__kk_wasm_iterable_max": .max,
        "__kk_wasm_iterable_min_or_null": .minOrNull,
        "__kk_wasm_iterable_max_or_null": .maxOrNull,
        "__kk_wasm_iterable_count": .count,
        "__kk_wasm_iterable_first": .first,
        "__kk_wasm_iterable_first_or_null": .firstOrNull,
        "__kk_wasm_iterable_last": .last,
        "__kk_wasm_iterable_last_or_null": .lastOrNull,
        "__kk_wasm_iterable_single": .single,
        "__kk_wasm_iterable_single_or_null": .singleOrNull,
        "__kk_wasm_iterable_element_at": .elementAt,
        "__kk_wasm_iterable_element_at_or_null": .elementAtOrNull,
    ]

    static let noOpRuntimeCallees: Set<String> = ["__kk_reflection_member_set_identity"]
    static let identityRuntimeCallees: Set<String> = ["__kk_throwable_captureStackTrace"]

    static func emittedBody(
        for name: String,
        argumentCount: Int,
        context ctx: WasmModuleContext,
        failureReason: inout WasmStubReason
    ) -> WasmFunctionBody? {
        if name == "__kk_wasm_decimal_parse_exact" {
            return WasmFunctionBody(bytes: WasmDecimalParserBody.bytes)
        }
        if let mask = kclassMetadataFlagMasks[name] {
            guard argumentCount == 1 else {
                failureReason = .invalidArity
                return nil
            }
            var code = WasmCode()
            emitKClassMetadataFlagBody(&code, ctx: ctx, mask: mask)
            return finish(code: &code, extraLocals: 1)
        }
        var code = WasmCode()
        if noOpRuntimeCallees.contains(name) {
            code.i64Const(0)
            return finish(code: &code, extraLocals: 0)
        }
        if identityRuntimeCallees.contains(name) {
            code.localGet(0)
            return finish(code: &code, extraLocals: 0)
        }
        if let tag = charsetTags[name] {
            code.i64Const(Int64(tag))
            return finish(code: &code, extraLocals: 0)
        }
        emitHashMapReceiverPrologue(&code, ctx: ctx, name: name, argumentCount: argumentCount)
        if let kind = tokenRegistrationKinds[name] {
            emitTokenRegisterBody(&code, ctx: ctx, kind: kind, argumentCount: argumentCount)
            return finish(code: &code, extraLocals: 0)
        }
        if let mask = kfunctionModifierFlagMasks[name] {
            guard argumentCount == 1 else { return nil }
            emitKFunctionModifierFlagBody(&code, ctx: ctx, mask: mask)
            return finish(code: &code, extraLocals: 1)
        }
        if let scalar = atomicScalars[name] {
            return emitAtomicScalarBody(ctx: ctx, word: scalar.word, operation: scalar.operation)
        }
        if let entry = mutableListDispatch[name] {
            emitMutableContainerDispatch(
                &code, ctx: ctx, argumentCount: argumentCount,
                interface: "kotlin.collections.MutableList", methodSlot: entry.slot,
                storageHelper: entry.storage, missingResult: 0,
                unregisteredStorageTypes: [L.listTypeID, L.arrayListTypeID, L.listViewTypeID],
                missingThrowable: entry.missingThrowable
            )
            return finish(code: &code, extraLocals: 1)
        }
        if let entry = primArrayListDispatch[name] {
            emitPrimArrayToListBody(&code, ctx: ctx, conv: entry.conversion,
                                    mutable: false, view: entry.view,
                                    argumentCount: argumentCount)
            return finish(code: &code, extraLocals: 7)
        }
        let groups: [EmittedBodyGroup] = [
            emittedAllocationAndArrayBody,
            emittedInputAndObjectModelBody,
            emittedTextAndListBody,
            emittedHashedCollectionBody,
            emittedTimeReflectionAndAtomicBody,
            emittedLazyResultAndRangeBody,
            emittedNumericBody,
            emittedStringAndCharBody,
            emittedAggregateAndRenderingBody,
        ]
        for group in groups {
            var isHandled = true
            let body = group(name, &code, argumentCount, ctx, &failureReason, &isHandled)
            if isHandled { return body }
        }
        if let mode = iterCollectModes[name] {
            emitIterCollectBody(&code, ctx: ctx, mode: mode, argumentCount: argumentCount)
            return finish(code: &code, extraLocals: 8)
        }
        if let mode = iterScalarModes[name] {
            emitIterScalarBody(&code, ctx: ctx, mode: mode, argumentCount: argumentCount)
            return finish(code: &code, extraLocals: 4)
        }
        return emittedThrowableBody(for: name, argumentCount: argumentCount, context: ctx)
    }

    private typealias EmittedBodyGroup = (
        String, inout WasmCode, Int, WasmModuleContext, inout WasmStubReason, inout Bool
    ) -> WasmFunctionBody?

    private static func emittedAllocationAndArrayBody(
        _ name: String,
        _ code: inout WasmCode,
        argumentCount: Int,
        context ctx: WasmModuleContext,
        failureReason: inout WasmStubReason,
        isHandled: inout Bool
    ) -> WasmFunctionBody? {
        let extraLocals: Int
        switch name {
        case "$__kk_wasm_alloc":
            extraLocals = 5
            emitAllocBody(&code, ctx: ctx)
        case "$__kk_wasm_copy_vtable":
            extraLocals = 1
            emitCopyVtableBody(&code, ctx: ctx)
        case "$__kk_wasm_is_assignable":
            extraLocals = 4
            emitIsAssignableBody(&code, ctx: ctx)
        case "__kk_wasm_itable_lookup":
            extraLocals = 6
            emitItableLookupBody(&code, ctx: ctx)
        case "kk_object_new":
            extraLocals = 2
            emitObjectNewBody(&code, ctx: ctx)
        case "$__kk_wasm_throwable_new":
            extraLocals = 1
            emitThrowableNewBody(&code, ctx: ctx)
        case "$__kk_wasm_class_prefix":
            extraLocals = 0
            emitClassPrefixBody(&code, ctx: ctx)
        case _ where name.hasPrefix(hashMapMemberPrefix):
            extraLocals = 0
            emitHashMapMemberBody(&code, ctx: ctx, name: name, argumentCount: argumentCount)
        case "__kk_hash_map_storage":
            extraLocals = 1
            emitHashMapStorageBody(&code, ctx: ctx)
        case "__kk_uuid_fromLongs":
            extraLocals = 2
            emitUuidFromLongsBody(&code, ctx: ctx)
        case "__kk_uuid_lexicalOrder":
            extraLocals = 1
            emitComparatorFactoryBody(&code, ctx: ctx, descending: false, argumentCount: argumentCount)
        case "__kk_wasm_uuid_compare":
            extraLocals = 0
            emitUuidCompareBody(&code, ctx: ctx)
        case "kk_job_key":
            extraLocals = 1
            // Job.Key is a stateless companion, independent of scheduling.
            // Preserve one identity per module and its source Key conformance.
            let typeID = stableNominalTypeID("kotlinx.coroutines.Job.Key")
            let cached = ctx.module.addGlobal(initialValue: 0, name: "$__kk_job_key_cache")
            code.globalGet(cached)
            code.localTee(0)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.i64Const(2)
            code.i64Const(typeID)
            emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
            code.localSet(0)
            code.i64Const(typeID)
            code.i64Const(stableNominalTypeID("kotlin.coroutines.CoroutineContext.Key"))
            emitHelperCall(&code, ctx: ctx, "__kk_type_register_iface", 2)
            code.op(WasmOpcode.drop)
            code.i64Const(typeID)
            code.i64Const(stableNominalTypeID("kotlin.Any"))
            emitHelperCall(&code, ctx: ctx, "__kk_type_register_super", 2)
            code.op(WasmOpcode.drop)
            code.localGet(0)
            code.globalSet(cached)
            code.end()
            code.localGet(0)
        case "kk_job_key_get":
            extraLocals = 0
            // This raw ABI returns the default Job key for genuine Job
            // carriers. Ordinary source key access still dispatches its
            // actual override; no lifecycle state is inferred here.
            code.localGet(0)
            code.i64Const(Int64(bitPattern: UInt64(stableNominalTypeID("kotlinx.coroutines.Job")) << 9 | 6))
            emitHelperCall(&code, ctx: ctx, "kk_op_is", 2)
            code.i64Truthy()
            code.openIf(result: .i64)
            emitHelperCall(&code, ctx: ctx, "kk_job_key", 0)
            code.elseBranch()
            code.i64Const(L.nullSentinel)
            code.end()
        case "kk_non_cancellable_instance":
            // Native returns a preallocated immortal handle; the wasm object
            // model allocates the singleton box lazily and caches it in a
            // module global so every reference sees one identity.
            extraLocals = 1
            let cached = ctx.module.addGlobal(initialValue: 0, name: "$__kk_non_cancellable_instance")
            code.globalGet(cached)
            code.localTee(0)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.i64Const(4)
            code.i64Const(L.nonCancellableTypeID)
            emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
            code.localSet(0)
            // Mirror the source inheritance and Native singleton metadata.
            // These edges describe identity only; they do not implement Job
            // lifecycle methods or create a scheduler.
            let job = stableNominalTypeID("kotlinx.coroutines.Job")
            let abstractElement = stableNominalTypeID("kotlin.coroutines.AbstractCoroutineContextElement")
            let element = stableNominalTypeID("kotlin.coroutines.CoroutineContext.Element")
            let context = stableNominalTypeID("kotlin.coroutines.CoroutineContext")
            for (child, parent, helper) in [
                (L.nonCancellableTypeID, job, "__kk_type_register_iface"),
                (L.nonCancellableTypeID, abstractElement, "__kk_type_register_super"),
                (job, element, "__kk_type_register_iface"),
                (abstractElement, element, "__kk_type_register_iface"),
                (element, context, "__kk_type_register_iface"),
            ] {
                code.i64Const(child)
                code.i64Const(parent)
                emitHelperCall(&code, ctx: ctx, helper, 2)
                code.op(WasmOpcode.drop)
            }
            code.localGet(0)
            code.globalSet(cached)
            code.end()
            code.localGet(0)
        case "__kk_bytearray_output_stream_new_default":
            extraLocals = 2
            emitByteOutputNewBody(&code, ctx: ctx, defaultCapacity: true)
        case "__kk_bytearray_output_stream_new":
            extraLocals = 2
            emitByteOutputNewBody(&code, ctx: ctx, defaultCapacity: false)
        case "__kk_bytearray_output_stream_to_byte_array":
            extraLocals = 2
            emitByteOutputSnapshotBody(&code, ctx: ctx)
        case "__kk_bytearray_output_stream_to_string":
            extraLocals = 0
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "__kk_bytearray_output_stream_to_byte_array", 1)
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "__kk_bytearray_decodeToString_charset", 2)
        case "__kk_bytearray_output_stream_size", "__kk_bytearray_output_stream_reset":
            extraLocals = 0
            emitByteOutputSizeOrResetBody(&code, ctx: ctx, reset: name == "__kk_bytearray_output_stream_reset")
        case "__kk_output_stream_write_byte":
            extraLocals = 2
            emitByteOutputWriteByteBody(&code, ctx: ctx)
        case "__kk_output_stream_write_bytes":
            extraLocals = 0
            emitByteOutputWriteBytesBody(&code, ctx: ctx)
        case "__kk_output_stream_write_range":
            extraLocals = 3
            emitByteOutputWriteRangeBody(&code, ctx: ctx)
        case "__kk_output_stream_flush", "__kk_output_stream_close_throwing":
            extraLocals = 0
            emitByteOutputGuard(&code, ctx: ctx)
            code.i64Const(0)
        case "$__kk_wasm_byte_output_reserve":
            extraLocals = 4
            emitByteOutputReserveBody(&code, ctx: ctx)
        case "kk_array_new", "kk_array_new_checked":
            extraLocals = 2
            if name == "kk_array_new_checked" {
                // Public constructors expose a typed negative-size failure;
                // the compiler-only raw allocator keeps its existing path.
                code.localGet(0)
                code.i64Const(0)
                code.op(WasmOpcode.i64LtS)
                code.openIf()
                code.localGet(0)
                code.i64Const(14) // raw signed Kotlin Int
                emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
                emitThrow(&code, ctx: ctx, ctorName: "kk_negative_array_size_exception_new_message")
                code.end()
            }
            emitArrayNewBody(&code, ctx: ctx)
        case "__kk_array_list_new_checked":
            extraLocals = 0
            code.localGet(0)
            code.i64Const(0)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            emitLiteralString(&code, ctx: ctx, "Illegal Capacity: ")
            code.localGet(0)
            code.i64Const(14)
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
            code.end()
            emitNewMutableList(&code, ctx: ctx)
        case "__kk_array_new_same_component":
            extraLocals = 2
            emitArrayNewSameComponentBody(&code, ctx: ctx)
        case "kk_array_op_cast", "kk_array_op_safe_cast":
            extraLocals = 0
            emitArrayOpCastBody(&code, ctx: ctx, safe: name == "kk_array_op_safe_cast")
        case "kk_array_of":
            extraLocals = 0
            code.localGet(0)
        case "kk_empty_array":
            extraLocals = 0
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
        case "kk_array_of_nulls":
            extraLocals = 2
            let addressLimit: Int64 = 1 << 32
            func rejectAllocation() {
                code.i64Const(1)
                code.globalSet(ctx.thrownGlobal)
                code.i64Const(0)
                code.op(WasmOpcode.return)
            }
            // Keep the full range/growth preflight: this helper must report
            // failures through thrownGlobal instead of a raw allocation trap.
            // Share the count bound with the raw array and object constructors.
            emitAllocationWordCountOutOfBounds(&code)
            code.openIf()
            // A negative public Array size has its own typed exception.
            // Nonnegative allocation-limit/growth failures keep their
            // original failure channel and never enter this branch.
            code.localGet(0)
            code.i64Const(0)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            code.localGet(0)
            code.i64Const(14) // raw signed Kotlin Int
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "kk_negative_array_size_exception_new_message", 1)
            code.globalSet(ctx.thrownGlobal)
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            rejectAllocation()
            code.end()
            code.globalGet(ctx.heapGlobal)
            code.op(WasmOpcode.i64Eqz)
            code.openIf(result: .i64)
            code.globalGet(ctx.dataEndGlobal)
            code.elseBranch()
            code.globalGet(ctx.heapGlobal)
            code.end()
            emitArrayStorageBytes(&code)
            code.i64Const(16)
            code.op(WasmOpcode.i64Add)
            code.op(WasmOpcode.i64Add)
            code.localTee(2)
            code.i64Const(addressLimit)
            code.op(WasmOpcode.i64GeU)
            code.openIf()
            rejectAllocation()
            code.end()
            code.op(WasmOpcode.memorySize)
            code.u(0)
            code.i64ExtendFromComparison()
            code.i64Const(16)
            code.op(WasmOpcode.i64Shl)
            code.localTee(1)
            code.localGet(2)
            code.op(WasmOpcode.i64LtU)
            code.openIf()
            code.localGet(2)
            code.localGet(1)
            code.op(WasmOpcode.i64Sub)
            code.i64Const(65_535)
            code.op(WasmOpcode.i64Add)
            code.i64Const(16)
            code.op(WasmOpcode.i64ShrU)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.memoryGrow)
            code.u(0)
            code.i32Const(-1)
            code.op(WasmOpcode.i32Eq)
            code.openIf()
            rejectAllocation()
            code.end()
            code.end()
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
            code.localSet(1)
            // The zeroed allocator is correct for primitive array
            // constructors, not for an erased nullable object-array slot.
            // Store the same null word that ordinary erased values use.
            code.i64Const(0)
            code.localSet(2)
            code.openBlock()
            code.openLoop()
            code.localGet(2)
            code.localGet(0)
            code.op(WasmOpcode.i64GeU)
            code.brIf(1)
            code.localGet(1)
            code.op(WasmOpcode.i32WrapI64)
            code.localGet(2)
            code.op(WasmOpcode.i32WrapI64)
            code.i32Const(8)
            code.op(WasmOpcode.i32Mul)
            code.op(WasmOpcode.i32Add)
            code.i64Const(L.nullSentinel)
            code.i64Store(offset: 0)
            code.localGet(2)
            code.i64Const(1)
            code.op(WasmOpcode.i64Add)
            code.localSet(2)
            code.br(0)
            code.end()
            code.end()
            code.localGet(1)
        case "__kk_array_copyOf", "__kk_wasm_prim_array_copy":
            extraLocals = 2
            emitArrayCopyBody(&code, ctx: ctx)
        case "__kk_immutable_blob_of":
            extraLocals = 3
            emitImmutableBlobBody(&code, ctx: ctx)
        case "kk_vararg_spread_concat":
            extraLocals = 6
            emitVarargSpreadConcatBody(&code, ctx: ctx)
        // The Native Float carrier is zero-extended IEEE binary32 bits;
        // Double carries all binary64 bits. No floating operation is needed:
        // preserving the word also preserves signed zero and NaN payloads.
        case "kk_native_byteArray_getFloatAt", "kk_native_byteArray_getUIntAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 4, signed: false, store: false)
        case "kk_native_byteArray_setFloatAt", "kk_native_byteArray_setUIntAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 4, signed: false, store: true)
        case "kk_native_byteArray_getDoubleAt", "kk_native_byteArray_getULongAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 8, signed: false, store: false)
        case "kk_native_byteArray_setDoubleAt", "kk_native_byteArray_setULongAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 8, signed: false, store: true)
        case "kk_native_byteArray_getByteAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 1, signed: true, store: false, allowImmutableBlob: true)
        case "kk_native_byteArray_setByteAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 1, signed: true, store: true)
        case "kk_native_byteArray_getShortAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 2, signed: true, store: false)
        case "kk_native_byteArray_setShortAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 2, signed: true, store: true)
        case "kk_native_byteArray_getIntAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 4, signed: true, store: false)
        case "kk_native_byteArray_setIntAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 4, signed: true, store: true)
        case "kk_native_byteArray_getLongAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 8, signed: true, store: false)
        case "kk_native_byteArray_setLongAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 8, signed: true, store: true)
        case "kk_native_byteArray_getUByteAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 1, signed: false, store: false)
        case "kk_native_byteArray_setUByteAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 1, signed: false, store: true)
        case "kk_native_byteArray_getUShortAt", "kk_native_byteArray_getCharAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 2, signed: false, store: false)
        case "kk_native_byteArray_setUShortAt", "kk_native_byteArray_setCharAt":
            extraLocals = 0
            emitNativeByteArrayIntegralBody(&code, byteCount: 2, signed: false, store: true)
        case "__kk_wasm_int_array_first_or_null", "__kk_wasm_int_array_last_or_null",
             "__kk_wasm_int_array_single_or_null":
            extraLocals = 1
            emitSignedArrayNullableEndpointBody(
                &code, ctx: ctx, argumentCount: argumentCount, wide: false,
                last: name == "__kk_wasm_int_array_last_or_null",
                single: name == "__kk_wasm_int_array_single_or_null"
            )
        case "__kk_wasm_long_array_first_or_null", "__kk_wasm_long_array_last_or_null",
             "__kk_wasm_long_array_single_or_null":
            extraLocals = 1
            emitSignedArrayNullableEndpointBody(
                &code, ctx: ctx, argumentCount: argumentCount, wide: true,
                last: name == "__kk_wasm_long_array_last_or_null",
                single: name == "__kk_wasm_long_array_single_or_null"
            )
        case "kk_array_get_inbounds":
            extraLocals = 0
            emitArrayGetInboundsBody(&code)
        case "kk_array_get":
            extraLocals = 0
            emitArrayGetBody(&code, ctx: ctx)
        case "kk_array_set", "kk_array_set_typed":
            extraLocals = 0
            emitArraySetBody(&code, ctx: ctx)
        case "kk_array_length", "kk_array_size",
             "__kk_array_size", "__kk_intArray_size", "__kk_longArray_size",
             "__kk_shortArray_size", "__kk_byteArray_size", "__kk_charArray_size",
             "__kk_booleanArray_size", "__kk_doubleArray_size",
             "__kk_floatArray_size", "__kk_uByteArray_size",
             "__kk_uShortArray_size", "__kk_uIntArray_size",
             "__kk_uLongArray_size":
            extraLocals = 0
            emitLoadMetaBody(&code)
        default:
            isHandled = false
            return nil
        }
        return finish(code: &code, extraLocals: extraLocals)
    }

    private static func emittedInputAndObjectModelBody(
        _ name: String,
        _ code: inout WasmCode,
        argumentCount: Int,
        context ctx: WasmModuleContext,
        failureReason: inout WasmStubReason,
        isHandled: inout Bool
    ) -> WasmFunctionBody? {
        let extraLocals: Int
        switch name {
        case "__kk_bytearrayinputstream_new":
            extraLocals = 3
            emitByteInputNewBody(&code, ctx: ctx, name: name)
        case "__kk_bytearray_inputStream":
            extraLocals = 3
            emitByteInputNewBody(&code, ctx: ctx, name: name)
        case "__kk_bytearray_inputStream_range":
            extraLocals = 3
            emitByteInputNewBody(&code, ctx: ctx, name: name)
        case "__kk_input_stream_read":
            extraLocals = 2
            emitByteInputReadBody(&code, ctx: ctx)
        case "__kk_input_stream_available_throwing":
            extraLocals = 0
            emitByteInputSimpleBody(&code, ctx: ctx, name: name)
        case "__kk_input_stream_skip":
            extraLocals = 1
            emitByteInputSimpleBody(&code, ctx: ctx, name: name)
        case "__kk_input_stream_read_bytes":
            extraLocals = 0
            emitByteInputReadBytesBody(&code, ctx: ctx)
        case "__kk_input_stream_read_range":
            extraLocals = 2
            emitByteInputReadRangeBody(&code, ctx: ctx)
        case "__kk_input_stream_readAllBytes":
            extraLocals = 2
            emitByteInputReadAllBody(&code, ctx: ctx)
        case "__kk_input_stream_mark":
            extraLocals = 0
            emitByteInputSimpleBody(&code, ctx: ctx, name: name)
        case "__kk_input_stream_reset":
            extraLocals = 0
            emitByteInputSimpleBody(&code, ctx: ctx, name: name)
        case "__kk_input_stream_mark_supported":
            extraLocals = 0
            emitByteInputSimpleBody(&code, ctx: ctx, name: name)
        case "__kk_input_stream_close_throwing":
            extraLocals = 0
            emitByteInputSimpleBody(&code, ctx: ctx, name: name)
        case "__kk_kotlin_version_current":
            extraLocals = 0
            let version = CodegenPhase.targetKotlinLanguageVersion
            code.i64Const(Int64((version.major << 16) | (version.minor << 8) | version.patch))
        case "__kk_reader_read":
            extraLocals = 0
            emitReaderReadBody(&code, ctx: ctx)
        case "__kk_reader_read_range":
            extraLocals = 3
            emitReaderReadRangeBody(&code, ctx: ctx)
        case "kk_array_is_empty":
            extraLocals = 0
            emitLoadMetaBody(&code)
            code.op(WasmOpcode.i64Eqz)
            code.i64ExtendFromComparison()
        case "__kk_mutex_create":
            extraLocals = 1
            emitMutexNewBody(&code, ctx: ctx)
        case "__kk_mutex_isLocked", "__kk_mutex_holdsLock", "__kk_mutex_tryLock",
             "__kk_mutex_tryLock_owner", "kk_mutex_unlock", "__kk_mutex_unlock_owner":
            extraLocals = 0
            emitMutexAccessBody(&code, ctx: ctx, name: name)
        case "__kk_thread_local_new":
            extraLocals = 1
            emitThreadLocalNewBody(&code, ctx: ctx)
        case "__kk_thread_local_has_value", "__kk_thread_local_value",
             "__kk_thread_local_store", "__kk_thread_local_remove":
            extraLocals = 0
            emitThreadLocalAccessBody(&code, ctx: ctx, name: name)
        case "kk_op_floor_div", "kk_op_lfloor_div",
             "kk_op_floor_mod", "kk_op_lfloor_mod":
            extraLocals = 1
            emitSignedFloorDivMod(&code, ctx: ctx, remainder: name.hasSuffix("_mod"))
        case "kk_any_to_string", "kk_any_to_string_nullable":
            // Body uses fixed locals 2...9; extras must cover index 9 for
            // whatever arity was requested first.
            extraLocals = max(0, 10 - argumentCount)
            emitAnyToStringBody(&code, ctx: ctx)
        case "__kk_any_to_string_throwing":
            guard argumentCount == 2 else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 1
            emitCheckedAnyToStringBody(&code, ctx: ctx)
        case "kk_structural_eq", "kk_structural_ne",
             "__kk_structural_eq_throwing":
            extraLocals = 0
            if name.hasSuffix("_throwing") {
                guard argumentCount == 2 else {
                    failureReason = .invalidArity
                    return nil
                }
                code.i64Const(0)
                code.globalSet(ctx.thrownGlobal)
            }
            emitStructuralEqBody(
                &code, ctx: ctx,
                negate: name == "kk_structural_ne")
        case "kk_nullable_primitive_eq", "kk_nullable_primitive_ne":
            extraLocals = 0
            emitNullablePrimitiveEqualityBody(
                &code, ctx: ctx,
                negate: name == "kk_nullable_primitive_ne")
        case "kk_tag_value_class_box":
            extraLocals = 1
            emitValueClassTagBody(&code, ctx: ctx)
        case "kk_tag_value_class_box_with_payload":
            extraLocals = 0
            emitValueClassPayloadTagBody(&code, ctx: ctx)
        case "kk_value_class_box_primitive":
            extraLocals = 0
            emitValueClassBoxBody(&code, ctx: ctx)
        case "kk_value_class_box":
            extraLocals = 1
            emitValueClassBoxBody(&code, ctx: ctx)
        case "kk_value_class_unbox":
            extraLocals = 0
            emitValueClassUnboxBody(&code, ctx: ctx)
        case "kk_throwable_is_cancellation":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
            code.i64Const(Self.stableNominalTypeID("kotlin.coroutines.cancellation.CancellationException"))
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_is_assignable", 2)
        case "kk_object_type_id":
            extraLocals = 0
            emitLoadTypeIDBody(&code)
        case "__kk_object_register_vtable_method":
            extraLocals = 4
            emitRegisterVtableBody(&code, ctx: ctx)
        case "kk_object_register_itable_method":
            extraLocals = 7
            emitRegisterItableMethodBody(&code, ctx: ctx)
        case "kk_object_register_itable_iface":
            extraLocals = 6
            emitRegisterItableIfaceBody(&code, ctx: ctx)
        case "__kk_type_register_super", "__kk_type_register_iface":
            extraLocals = 1
            emitRegisterTypeEdgeBody(&code, ctx: ctx)
        case "kk_op_is":
            extraLocals = 3
            emitOpIsBody(&code, ctx: ctx)
        case "kk_op_cast":
            extraLocals = 3
            emitOpCastBody(&code, ctx: ctx)
        case "kk_op_safe_cast":
            extraLocals = 0
            code.localGet(0)
            code.localGet(1)
            emitHelperCall(&code, ctx: ctx, "kk_op_is", 2)
            code.op(WasmOpcode.i64Eqz)
            code.openIf(result: .i64)
            code.i64Const(L.nullSentinel)
            code.elseBranch()
            code.localGet(0)
            code.end()
        case "kk_array_tag_type":
            extraLocals = 0
            emitArrayTagTypeBody(&code)
        default:
            isHandled = false
            return nil
        }
        return finish(code: &code, extraLocals: extraLocals)
    }

    private static func emittedTextAndListBody(
        _ name: String,
        _ code: inout WasmCode,
        argumentCount: Int,
        context ctx: WasmModuleContext,
        failureReason: inout WasmStubReason,
        isHandled: inout Bool
    ) -> WasmFunctionBody? {
        let extraLocals: Int
        switch name {
        case "__kk_string_writer_new_default":
            extraLocals = 2
            emitStringWriterNewBody(&code, ctx: ctx, defaultCapacity: true)
        case "__kk_string_writer_new":
            extraLocals = 2
            emitStringWriterNewBody(&code, ctx: ctx, defaultCapacity: false)
        case "__kk_string_writer_to_string":
            extraLocals = 0
            emitStringWriterToStringBody(&code, ctx: ctx)
        case "__kk_buffered_writer_write":
            extraLocals = 5
            emitStringWriterWriteBody(&code, ctx: ctx)
        case "__kk_buffered_writer_write_range":
            extraLocals = 0
            emitStringWriterRangeWriteBody(&code, ctx: ctx)
        case "__kk_buffered_writer_flush", "__kk_buffered_writer_close_throwing":
            extraLocals = 0
            // StringWriter has no external resource to flush or close.
            // Other Writer carriers are not implemented by Wasm yet.
            emitStringWriterGuard(&code, ctx: ctx)
            code.i64Const(0)
        case "__kk_string_copy_into_chararray":
            extraLocals = 4
            emitStringCopyIntoCharArrayBody(&code, ctx: ctx)
        case "__kk_bytearray_decodeToString":
            extraLocals = 0
            code.localGet(0)
            code.i64Const(0)
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "kk_array_size", 1)
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "__kk_bytearray_decodeToString_range_throw", 4)
        case "__kk_bytearray_decodeToString_range":
            extraLocals = 0
            code.localGet(0)
            code.localGet(1)
            code.localGet(2)
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "__kk_bytearray_decodeToString_range_throw", 4)
        case "__kk_bytearray_decodeToString_range_throw":
            extraLocals = 13
            emitByteArrayDecodeBody(&code, ctx: ctx)
        case "__kk_byteArray_toKString":
            extraLocals = 13
            emitByteArrayDecodeBody(&code, ctx: ctx, javaUTF8Semantics: false)
        case "__kk_bytearray_decodeToString_charset":
            extraLocals = 17
            emitByteArrayDecodeBody(&code, ctx: ctx, explicitCharset: true)
        case "__kk_chararray_range_to_string":
            extraLocals = 8
            emitCharArrayRangeToStringBody(&code, ctx: ctx)
        case "__kk_chararray_concatToString":
            extraLocals = 0
            emitIsNullish(&code, local: 0)
            code.openIf()
            emitLiteralString(&code, ctx: ctx, "")
            code.op(WasmOpcode.return)
            code.end()
            code.localGet(0)
            code.i64Const(0)
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.metaOffset)
            emitHelperCall(&code, ctx: ctx, "__kk_chararray_range_to_string", 3)
        case "__kk_string_literal_from_utf8":
            extraLocals = 1
            emitStringLiteralBody(&code, ctx: ctx)
        case "__kk_string_intern":
            extraLocals = 8
            let pool = ctx.module.addGlobal(initialValue: 0, name: "$__kk_string_intern_pool")
            emitStringInternBody(&code, ctx: ctx, poolGlobal: pool)
        case "__kk_println_raw":
            guard ctx.isWASI else {
                failureReason = .targetUnavailable
                return nil
            }
            ctx.module.addDataSegment(offset: L.newlineAddress, bytes: [0x0A])
            extraLocals = 0
            emitPrintBody(&code, ctx: ctx, newline: true)
        case "__kk_print_raw":
            guard ctx.isWASI else {
                failureReason = .targetUnavailable
                return nil
            }
            extraLocals = 0
            emitPrintBody(&code, ctx: ctx, newline: false)
        case "__kk_printStderr":
            guard ctx.isWASI else {
                failureReason = .targetUnavailable
                return nil
            }
            extraLocals = 0
            emitPrintBody(&code, ctx: ctx, newline: false, fd: 2)
        case "$__kk_println_stderr":
            guard ctx.isWASI else {
                failureReason = .targetUnavailable
                return nil
            }
            ctx.module.addDataSegment(offset: L.newlineAddress, bytes: [0x0A])
            extraLocals = 0
            emitPrintBody(&code, ctx: ctx, newline: true, fd: 2)
        case "__kk_console_stdout_close", "__kk_console_stderr_close":
            extraLocals = 0
            let closedGlobal = ctx.module.addGlobal(
                initialValue: 0,
                name: consoleClosedGlobalName(
                    fd: name == "__kk_console_stderr_close" ? 2 : 1
                )
            )
            code.i64Const(1)
            code.globalSet(closedGlobal)
            code.i64Const(0)
        case "kk_string_length", "__kk_string_struct_get_length":
            extraLocals = 0
            code.localGet(0)
            code.i64Const(-1)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_string_utf16_cursor", 2)
        case "kk_string_get", "__kk_string_get_flat":
            extraLocals = 2
            emitStringUTF16GetBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_string_firstOrNull_flat", "__kk_string_lastOrNull_flat", "__kk_string_singleOrNull_flat":
            extraLocals = 1
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "kk_string_length", 1)
            code.localTee(1)
            if name == "__kk_string_singleOrNull_flat" {
                code.i64Const(1)
                code.op(WasmOpcode.i64Ne)
            } else {
                code.op(WasmOpcode.i64Eqz)
            }
            code.returnIf(L.nullSentinel)
            code.localGet(0)
            if name == "__kk_string_lastOrNull_flat" {
                code.localGet(1)
                code.i64Const(1)
                code.op(WasmOpcode.i64Sub)
            } else {
                code.i64Const(0)
            }
            emitHelperCall(&code, ctx: ctx, "kk_string_get", 2)
        case "__kk_charset_name":
            extraLocals = 0
            emitCharsetNameBody(&code, ctx: ctx)
        case "__kk_string_concat_flat":
            extraLocals = 9
            emitConcatFlatBody(&code, ctx: ctx)
        case "__kk_string_toByteArray_flat", "__kk_string_encodeToByteArray_flat":
            extraLocals = 0
            // The native aliases encode the complete logical UTF-16 span.
            code.localGet(0)
            code.i64Const(0)
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "kk_string_length", 1)
            emitHelperCall(&code, ctx: ctx, "__kk_string_encodeToByteArray_range_flat", 3)
        case "__kk_string_encodeToByteArray_range_flat":
            extraLocals = 12
            emitStringEncodeUTF16SpanBody(&code, ctx: ctx)
        case "__kk_string_encodeToByteArray_charset_flat", "__kk_string_toByteArray_charset_flat":
            extraLocals = 14
            emitStringEncodeUTF16SpanBody(&code, ctx: ctx, explicitCharset: true)
        case "__kk_string_equals_flat":
            extraLocals = 4
            emitStringEqualsFlatBody(&code, ctx: ctx)
        case "__kk_string_first_flat", "__kk_string_last_flat", "__kk_string_single_flat":
            extraLocals = 1
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "kk_string_length", 1)
            code.localTee(1)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            emitLiteralString(&code, ctx: ctx, "Char sequence is empty.")
            emitThrow(&code, ctx: ctx, ctorName: "__kk_no_such_element_exception_new_message")
            code.end()
            if name == "__kk_string_single_flat" {
                code.localGet(1)
                code.i64Const(1)
                code.op(WasmOpcode.i64Ne)
                code.openIf()
                emitLiteralString(&code, ctx: ctx, "Char sequence has more than one element.")
                emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
                code.end()
            }
            code.localGet(0)
            if name == "__kk_string_last_flat" {
                code.localGet(1)
                code.i64Const(1)
                code.op(WasmOpcode.i64Sub)
            } else {
                code.i64Const(0)
            }
            emitHelperCall(&code, ctx: ctx, "kk_string_get", 2)
        case "kk_string_compareTo_flat", "__kk_string_compareTo_member":
            extraLocals = 5
            emitStringCompareUTF16Body(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_list_of", "__kk_array_list_of":
            extraLocals = 1
            emitListBoxBody(
                &code, ctx: ctx,
                typeID: name == "__kk_array_list_of" ? L.arrayListTypeID : L.listTypeID,
                readOnly: name == "__kk_list_of",
                arrayLocal: 0, countLocal: 1, objectLocal: argumentCount
            )
            code.localGet(argumentCount)
        case "__kk_singleton_list_of":
            // Preserve the element's erased carrier (including null) and
            // reuse the ordinary read-only List representation.
            extraLocals = 1
            code.i64Const(1)
            emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
            code.localSet(1)
            code.localGet(1)
            code.i64Const(0)
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "kk_array_set", 3)
            code.op(WasmOpcode.drop)
            code.localGet(1)
            code.i64Const(1)
            emitHelperCall(&code, ctx: ctx, "__kk_list_of", 2)
        case "__kk_emptyList":
            extraLocals = 2
            // The explicit emptyList factory is a canonical read-only singleton.
            // Keep its identity separate from fresh mutable empty list storage.
            let cached = ctx.module.addGlobal(initialValue: 0, name: "$__kk_emptyList_cache")
            code.globalGet(cached)
            code.localTee(1)
            code.i64Truthy()
            code.openIf()
            code.localGet(1)
            code.op(WasmOpcode.return)
            code.end()
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "kk_array_new", 1)
            code.localSet(0)
            emitListBoxBody(
                &code, ctx: ctx,
                typeID: L.listTypeID, readOnly: true,
                arrayLocal: 0, countLocal: nil, objectLocal: 1
            )
            code.localGet(1)
            code.globalSet(cached)
            code.localGet(1)
        case "__kk_builder_list_new":
            extraLocals = 2
            // The Native bridge clamps negative internal capacity hints to
            // zero. The public buildList overload validates its capacity.
            code.localGet(0)
            code.i64Const(0)
            code.op(WasmOpcode.i64LtS)
            code.openIf(result: .i64)
            code.i64Const(0)
            code.elseBranch()
            code.localGet(0)
            code.end()
            // Preflight the requested storage using the checked allocation
            // path. The raw builder ABI is nonthrowing, so a failed allocation
            // must trap instead of returning a zero handle or using bad storage.
            emitHelperCall(&code, ctx: ctx, "kk_array_of_nulls", 1)
            code.localTee(1)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.op(WasmOpcode.unreachable)
            code.end()
            // The builder is not an ArrayList. It uses the ordinary List
            // carrier with writable storage until __kk_builder_list_freeze.
            emitListBoxBody(
                &code, ctx: ctx, typeID: L.listTypeID, readOnly: false,
                arrayLocal: 1, countLocal: nil, objectLocal: 2
            )
            code.localGet(2)
        case "__kk_builder_list_freeze", "__kk_array_list_is_read_only":
            extraLocals = 0
            emitListFreezeOrReadOnlyBody(&code, ctx: ctx, freeze: name == "__kk_builder_list_freeze")
        case "__kk_list_size_checked":
            extraLocals = 1
            emitCheckedListSizeBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_list_size", "__kk_set_size":
            extraLocals = 0
            emitViewStaleCheck(&code, ctx: ctx, thrownReturn: 0)
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
        case "__kk_list_check_modification", "__kk_wasm_view_check":
            extraLocals = 1
            emitViewCheckBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_list_effective_read_only":
            extraLocals = 0
            emitEffectiveListReadOnlyBody(&code)
        case "__kk_wasm_list_modcount":
            extraLocals = 0
            emitListModCountBody(&code, ctx: ctx)
        case "kk_list_subList":
            extraLocals = 5
            emitListSubListBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_list_get":
            extraLocals = 2
            emitViewStaleCheck(&code, ctx: ctx, thrownReturn: 0)
            emitListGetBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_enum_entries_get":
            extraLocals = 2
            // EnumEntries shares the read-only list representation, and this
            // entry point returns its existing boxed value without conversion.
            emitListGetBody(&code, ctx: ctx, argumentCount: argumentCount, throwsIndexError: true)
        case "__kk_wasm_mutable_list_set_storage":
            extraLocals = 1
            emitMutableListSetBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_mutable_list_add_storage":
            extraLocals = 5
            emitMutableListAddBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_mutable_list_add_at_storage":
            extraLocals = 5
            emitMutableListAddBody(&code, ctx: ctx, argumentCount: argumentCount, indexed: true)
        case "__kk_wasm_mutable_list_add_all_storage", "__kk_wasm_mutable_list_add_all_at_storage":
            extraLocals = 8
            emitMutableListAddAllBody(
                &code, ctx: ctx, argumentCount: argumentCount,
                indexed: name == "__kk_wasm_mutable_list_add_all_at_storage"
            )
        case "__kk_wasm_mutable_list_remove_at_storage":
            extraLocals = 4
            emitMutableListRemoveAtBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_mutable_list_clear_storage":
            extraLocals = 1
            emitMutableListClearBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_list_to_list":
            extraLocals = 5
            emitViewStaleCheck(&code, ctx: ctx, thrownReturn: 0)
            emitListToListBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "kk_array_toMutableList":
            extraLocals = 7
            emitPrimArrayToListBody(&code, ctx: ctx, conv: .raw,
                                    mutable: true, view: false,
                                    argumentCount: argumentCount)
        case "__kk_wasm_prim_array_to_mutable_list":
            extraLocals = 7
            emitPrimArrayToListBody(&code, ctx: ctx, conv: .byTypeTag,
                                    mutable: true, view: false,
                                    argumentCount: argumentCount)
        case "__kk_chararray_copy_range":
            extraLocals = 0
            // StringBuilder validates these spans before calling this
            // non-throwing CharArray ABI. Treat null/empty/invalid spans as
            // no-ops without computing a Wasm address outside the array.
            code.localGet(4)
            code.i64Const(0)
            code.op(WasmOpcode.i64LeS)
            code.returnIf(0)
            for (array, offset) in [(0, 1), (2, 3)] {
                emitIsNullish(&code, local: array)
                code.localGet(offset)
                code.i64Const(0)
                code.op(WasmOpcode.i64LtS)
                code.op(WasmOpcode.i32Or)
                code.returnIf(0)
                emitLoadAt(&code, baseLocal: array, byteOffset: L.metaOffset)
                code.localGet(offset)
                code.op(WasmOpcode.i64Sub)
                code.localGet(4)
                code.op(WasmOpcode.i64LtS)
                code.returnIf(0)
            }

            // Each CharArray element occupies one i64 word. memory.copy is
            // overlap-safe for in-place insertion and deletion in the buffer.
            for (array, offset) in [(2, 3), (0, 1)] {
                code.localGet(array)
                code.localGet(offset)
                code.i64Const(8)
                code.op(WasmOpcode.i64Mul)
                code.op(WasmOpcode.i64Add)
                code.op(WasmOpcode.i32WrapI64)
            }
            code.localGet(4)
            code.i64Const(8)
            code.op(WasmOpcode.i64Mul)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.truncSatPrefix)
            code.u(WasmOpcode.memoryCopySubopcode)
            code.u(0)
            code.u(0)
            code.i64Const(0)
        default:
            isHandled = false
            return nil
        }
        return finish(code: &code, extraLocals: extraLocals)
    }

    private static func emittedHashedCollectionBody(
        _ name: String,
        _ code: inout WasmCode,
        argumentCount: Int,
        context ctx: WasmModuleContext,
        failureReason: inout WasmStubReason,
        isHandled: inout Bool
    ) -> WasmFunctionBody? {
        let extraLocals: Int
        switch name {
        case "__kk_set_iterator_checked":
            extraLocals = 1
            emitCheckedSetIteratorBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_list_iterator_checked":
            extraLocals = 1
            emitCheckedListIteratorBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_list_listIterator_checked":
            extraLocals = 1
            emitCheckedListIteratorFromStartBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "kk_list_iterator":
            // Iterator box: slot2 = list, slot3 = index, slot4 = expected
            // modCount (concurrent-modification sentinel). Five slots —
            // offsets 16/24/32 must stay inside the allocation.
            extraLocals = 1
            code.i64Const(5)
            code.i64Const(L.listIteratorTypeID)
            emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
            code.localSet(argumentCount)
            emitStoreAt(&code, baseLocal: argumentCount, byteOffset: L.listArrayOffset, valueLocal: 0)
            emitStoreAtConst(&code, baseLocal: argumentCount, byteOffset: L.listCountOffset, value: 0)
            emitAddress(&code, baseLocal: argumentCount, byteOffset: L.listFlagsOffset)
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_list_modcount", 1)
            code.i64Store(offset: 0)
            emitIteratorItableRegistration(
                &code, ctx: ctx, objectLocal: argumentCount,
                hasNextHelper: "kk_list_iterator_hasNext",
                nextHelper: "kk_list_iterator_next"
            )
            code.localGet(argumentCount)
        case "__kk_list_listIterator":
            extraLocals = 1
            emitReadOnlyListIteratorBody(&code, ctx: ctx)
        case "kk_list_iterator_hasPrevious", "kk_list_iterator_nextIndex", "kk_list_iterator_previousIndex":
            extraLocals = 0
            emitListIteratorCursorQuery(&code, ctx: ctx, name: name)
        case "kk_list_iterator_hasNext":
            extraLocals = 1
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
            code.localSet(argumentCount)
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
            emitLoadAt(&code, baseLocal: argumentCount, byteOffset: L.listCountOffset)
            code.op(WasmOpcode.i64LtS)
            code.i64ExtendFromComparison()
        case "kk_list_iterator_next", "kk_list_iterator_previous":
            extraLocals = 3
            emitListIteratorStepBody(
                &code, ctx: ctx, argumentCount: argumentCount, backward: name == "kk_list_iterator_previous"
            )
        case "__kk_wasm_elem_eq":
            extraLocals = 12
            emitElemEqBody(&code, ctx: ctx)
        case "kk_any_member_hashCode", "kk_any_hashCode", "__kk_any_hashCode_throwing":
            extraLocals = 0
            if name.hasSuffix("_throwing") {
                guard argumentCount == 2 else {
                    failureReason = .invalidArity
                    return nil
                }
                code.i64Const(0)
                code.globalSet(ctx.thrownGlobal)
            }
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_hash", 1)
        case "kk_any_member_equals":
            extraLocals = 0
            code.localGet(0)
            code.localGet(1)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_elem_eq", 2)
        case "kk_any_member_to_string":
            extraLocals = 0
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_obj_to_string", 1)
        case "__kk_any_member_to_string_throwing":
            extraLocals = 0
            code.i64Const(0)
            code.globalSet(ctx.thrownGlobal)
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_obj_to_string", 1)
        case "__kk_wasm_identity_eq":
            extraLocals = 0
            emitIdentityEqBody(&code)
        case "__kk_wasm_identity_hash":
            extraLocals = 0
            emitIdentityHashBody(&code)
        case "kk_native_identityHashCode":
            extraLocals = 0
            emitNativeIdentityHashBody(&code)
        case "__kk_wasm_obj_to_string":
            extraLocals = 0
            emitObjToStringBody(&code, ctx: ctx)
        case "__kk_wasm_elem_hash":
            extraLocals = 7
            emitElemHashBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_collection_hash":
            extraLocals = 6
            emitCollectionHashBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_contains_all":
            extraLocals = 2
            emitContainsAllBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_triple_new":
            guard argumentCount == 3 else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 1
            code.i64Const(5)
            code.i64Const(stableNominalTypeID("kotlin.Triple"))
            emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
            code.localSet(argumentCount)
            emitStoreAt(&code, baseLocal: argumentCount, byteOffset: L.tripleFirstOffset, valueLocal: 0)
            emitStoreAt(&code, baseLocal: argumentCount, byteOffset: L.tripleSecondOffset, valueLocal: 1)
            emitStoreAt(&code, baseLocal: argumentCount, byteOffset: L.tripleThirdOffset, valueLocal: 2)
            code.localGet(argumentCount)
        case "__kk_triple_first", "__kk_triple_second", "__kk_triple_third":
            guard argumentCount == 1 else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 0
            let offset: Int64
            switch name {
            case "__kk_triple_first": offset = L.tripleFirstOffset
            case "__kk_triple_second": offset = L.tripleSecondOffset
            default: offset = L.tripleThirdOffset
            }
            emitLoadAt(&code, baseLocal: 0, byteOffset: offset)
        case "__kk_pair_new":
            extraLocals = 1
            emitPairNewBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_pair_first":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.pairFirstOffset)
        case "__kk_pair_second":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.pairMapRefOffset)
            code.op(WasmOpcode.i64Eqz)
            code.openIf(result: .i64)
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.pairSecondOffset)
            code.elseBranch()
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.pairMapRefOffset)
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.pairMapKeyOffset)
            emitHelperCall(&code, ctx: ctx, "__kk_map_get", 2)
            code.end()
        case "__kk_set_of", "__kk_set_of_not_null", "__kk_set_of_not_null_single",
             "__kk_hash_set_of", "__kk_linked_hash_set_of":
            extraLocals = 9
            emitSetOfBody(&code, ctx: ctx, name: name, argumentCount: argumentCount)
        case "__kk_hash_set_new_checked":
            extraLocals = 0
            code.i64Const(0)
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "__kk_hash_set_of", 2)
        case "__kk_emptySet":
            extraLocals = 0
            code.i64Const(0)
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "__kk_set_of", 2)
        case "__kk_set_contains":
            extraLocals = 3
            emitSetContainsBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_mutable_collection_add_throwing":
            extraLocals = 1
            emitMutableCollectionAddBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_mutable_set_add":
            extraLocals = 6
            emitMutableSetAddBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_mutable_set_remove":
            extraLocals = 5
            emitMutableSetRemoveBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_mutable_set_clear":
            extraLocals = 0
            emitRejectReadOnlySet(&code, ctx: ctx)
            emitStoreAtConst(&code, baseLocal: 0, byteOffset: L.listCountOffset, value: 0)
            emitBumpModCount(&code, baseLocal: 0, byteOffset: L.listFlagsOffset)
            code.i64Const(0)
        case "__kk_map_of", "__kk_hash_map_of", "__kk_linked_hash_map_of",
             "__kk_emptyMap":
            extraLocals = argumentCount >= 3 ? 11 : 5
            emitMapOfBody(&code, ctx: ctx, name: name, argumentCount: argumentCount)
        case "__kk_map_of_pairs", "__kk_hash_map_of_pairs",
             "__kk_linked_hash_map_of_pairs":
            extraLocals = 7
            emitMapOfPairsBody(&code, ctx: ctx, name: name, argumentCount: argumentCount)
        case "__kk_map_freeze", "__kk_builder_map_freeze":
            extraLocals = 0
            emitMapFreezeBody(&code)
        case "__kk_map_set_access_order":
            extraLocals = 0
            code.i64Const(0)
        case "__kk_set_freeze", "__kk_builder_set_freeze":
            extraLocals = 0
            code.localGet(0)
        case "__kk_map_size":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapCountOffset)
        case "__kk_map_size_checked":
            extraLocals = 1
            emitCheckedMapPropertyBody(
                &code, ctx: ctx, argumentCount: argumentCount,
                methodSlot: 6, propertyName: "size", fallbackHelper: "__kk_map_size"
            )
        case "__kk_map_is_empty":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapCountOffset)
            code.op(WasmOpcode.i64Eqz)
            code.i64ExtendFromComparison()
        case "__kk_map_get":
            extraLocals = 1
            emitMapGetBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_map_contains_key":
            extraLocals = 0
            code.localGet(0)
            code.localGet(1)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_map_index_of", 2)
            code.i64Const(0)
            code.op(WasmOpcode.i64GeS)
            code.i64ExtendFromComparison()
        case "__kk_map_contains_value":
            extraLocals = 3
            emitMapContainsValueBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_map_keys":
            extraLocals = 4
            emitMapViewBody(&code, ctx: ctx, view: .keys, argumentCount: argumentCount)
        case "__kk_map_keys_checked":
            extraLocals = 1
            emitCheckedMapPropertyBody(
                &code, ctx: ctx, argumentCount: argumentCount,
                methodSlot: Int64(RuntimeCollectionInterfaceSlots.Map.keys),
                propertyName: "keys", fallbackHelper: "__kk_map_keys"
            )
        case "__kk_map_values":
            extraLocals = 4
            emitMapViewBody(&code, ctx: ctx, view: .values, argumentCount: argumentCount)
        case "__kk_map_values_checked":
            extraLocals = 1
            emitCheckedMapPropertyBody(
                &code, ctx: ctx, argumentCount: argumentCount,
                methodSlot: Int64(RuntimeCollectionInterfaceSlots.Map.values),
                propertyName: "values", fallbackHelper: "__kk_map_values"
            )
        case "__kk_map_entries":
            extraLocals = 4
            emitMapViewBody(&code, ctx: ctx, view: .entries, argumentCount: argumentCount)
        case "__kk_map_entries_checked":
            extraLocals = 1
            emitCheckedMapPropertyBody(
                &code, ctx: ctx, argumentCount: argumentCount,
                methodSlot: 4, propertyName: "entries", fallbackHelper: "__kk_map_entries"
            )
        case "__kk_mutable_map_put":
            extraLocals = 1
            emitMutableContainerDispatch(
                &code, ctx: ctx, argumentCount: argumentCount,
                interface: "kotlin.collections.MutableMap", methodSlot: 0,
                storageHelper: "__kk_wasm_mutable_map_put_storage", missingResult: L.nullSentinel,
                unregisteredStorageTypes: [
                    stableNominalTypeID("kotlin.collections.Map"),
                    stableNominalTypeID("kotlin.collections.HashMap"),
                    stableNominalTypeID("kotlin.collections.LinkedHashMap"),
                ]
            )
        case "__kk_wasm_mutable_map_put_storage":
            extraLocals = 8
            emitMutableMapPutBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_mutable_map_remove":
            extraLocals = 6
            emitMutableMapRemoveBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_mutable_map_clear":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.mapFlagsOffset)
            code.i64Const(1)
            code.op(WasmOpcode.i64And)
            code.i64Truthy()
            code.openIf()
            emitHelperCall(&code, ctx: ctx, "__kk_unsupported_operation_exception_new", 0)
            code.globalSet(ctx.thrownGlobal)
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            emitStoreAtConst(&code, baseLocal: 0, byteOffset: L.mapCountOffset, value: 0)
            emitBumpModCount(&code, baseLocal: 0, byteOffset: L.mapFlagsOffset)
            code.i64Const(0)
        case "__kk_mutable_map_entry_setValue":
            extraLocals = 2
            emitMutableMapEntrySetValueBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_map_index_of":
            extraLocals = 5
            emitMapIndexOfBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_mutable_map_putAll":
            extraLocals = 5
            emitMutableMapPutAllBody(&code, ctx: ctx, argumentCount: argumentCount)
        // `$__kk_wasm_token_record_get(token) -> record|0`: linear scan of
        // the global `{count@0, cap@8, pairs@16}` table.
        case "$__kk_wasm_token_record_get":
            extraLocals = 3
            emitTokenRecordGetBody(&code, ctx: ctx)
        case "$__kk_wasm_token_record":
            extraLocals = 5
            emitTokenRecordBody(&code, ctx: ctx)
        case "$__kk_wasm_reglist_add":
            extraLocals = 1
            emitReglistAddBody(&code, ctx: ctx)
        case wasiCloseBridge:
            guard let fdCloseImport = ctx.fdCloseImport, argumentCount == 1 else {
                failureReason = argumentCount != 1 ? .invalidArity : ctx.unavailableHostReason
                return nil
            }
            extraLocals = 1
            code.localGet(0)
            code.i64Const(0)
            code.op(WasmOpcode.i64LtS)
            code.openIf()
            emitLiteralString(&code, ctx: ctx, "Stream Closed")
            emitThrow(&code, ctx: ctx, ctorName: "$__kk_wasm_io_exception_new_message")
            code.end()
            code.localGet(0)
            code.op(WasmOpcode.i32WrapI64)
            code.call(fdCloseImport)
            code.op(WasmOpcode.i64ExtendI32U)
            code.localTee(1)
            code.i64Truthy()
            code.openIf()
            code.localGet(1)
            code.i64Const(8) // WASI errno::badf
            code.op(WasmOpcode.i64Eq)
            code.openIf(result: .i64)
            emitLiteralString(&code, ctx: ctx, "Close failed: Bad file descriptor")
            code.elseBranch()
            emitLiteralString(&code, ctx: ctx, "Close failed: WASI errno ")
            code.localGet(1)
            code.i64Const(1)
            emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            code.end()
            emitThrow(&code, ctx: ctx, ctorName: "$__kk_wasm_io_exception_new_message")
            code.end()
            code.i64Const(0)
        case wasiReadBridge:
            guard let fdReadImport = ctx.fdReadImport, argumentCount == 4 else {
                failureReason = argumentCount != 4 ? .invalidArity : ctx.unavailableHostReason
                return nil
            }
            extraLocals = 4
            emitWASIFileReadBody(&code, ctx: ctx, fdReadImport: fdReadImport)
        case wasiWriteBridge:
            guard ctx.isWASI, ctx.fdWriteImport >= 0, argumentCount == 4 else {
                failureReason = argumentCount != 4 ? .invalidArity : ctx.unavailableHostReason
                return nil
            }
            extraLocals = 5
            emitWASIFileWriteBody(&code, ctx: ctx, fdWriteImport: ctx.fdWriteImport)
        case randomSeedBridge:
            guard let randomGetImport = ctx.randomGetImport, argumentCount == 0 else {
                failureReason = argumentCount != 0 ? .invalidArity : ctx.unavailableHostReason
                return nil
            }
            if !ctx.isWASI {
                extraLocals = 0
                code.call(randomGetImport)
                break
            }
            extraLocals = 1
            // Preview 1 accepts an unaligned byte buffer and fills exactly eight bytes.
            let address = Int32(truncatingIfNeeded: ctx.dataOffset(for: Array(repeating: 0, count: 8)))
            code.i32Const(address)
            code.i32Const(8)
            code.call(randomGetImport)
            code.openIf()
            // This nonthrowing ABI must never substitute a predictable seed on host error.
            code.op(WasmOpcode.unreachable)
            code.end()
            code.i32Const(address)
            code.i64Load(offset: 0)
            code.localSet(0)
            code.i32Const(address)
            code.i64Const(0)
            code.i64Store(offset: 0)
            code.localGet(0)
        case let name where clockBridges[name] != nil:
            guard clockBridges[name]?.arity == argumentCount, ctx.hasClockImport(for: name) else {
                failureReason = clockBridges[name]?.arity != argumentCount ? .invalidArity : ctx.unavailableHostReason
                return nil
            }
            let instant = name == "kk_clock_system_now"
            extraLocals = instant && ctx.isWASI ? 1 : 0
            if instant {
                if let clock = ctx.jsClockImports[.instant] {
                    code.call(clock)
                } else {
                    code.i64Const(0)
                    emitHelperCall(&code, ctx: ctx, "$__kk_wasm_clock_timestamp", 1)
                    code.localTee(0)
                    code.i64Const(1_000_000_000)
                    code.op(WasmOpcode.i64DivU)
                    code.localGet(0)
                    code.i64Const(1_000_000_000)
                    code.op(WasmOpcode.i64RemU)
                }
                emitHelperCall(&code, ctx: ctx, "kk_instant_from_epoch_seconds", 2)
            } else if name == "__kk_system_currentTimeMillis" || name == "__kk_system_getTimeMillis" {
                if let clock = ctx.jsClockImports[.realtime] {
                    code.call(clock)
                } else {
                    code.i64Const(0)
                    emitHelperCall(&code, ctx: ctx, "$__kk_wasm_clock_timestamp", 1)
                }
                code.i64Const(1_000_000)
                code.op(WasmOpcode.i64DivU)
            } else {
                emitHelperCall(&code, ctx: ctx, "$__kk_wasm_monotonic_now", 0)
                if name == "__kk_system_getTimeMicros" {
                    // Match Native: saturate the monotonic nanoseconds before
                    // converting the signed reading to microseconds.
                    code.i64Const(1_000)
                    code.op(WasmOpcode.i64DivS)
                }
            }
        case let name where instantAccessorOffsets[name] != nil:
            guard argumentCount == 1, let offset = instantAccessorOffsets[name] else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 0
            emitInstantReceiverGuard(&code, ctx: ctx, receiver: 0)
            emitLoadAt(&code, baseLocal: 0, byteOffset: offset)
        default:
            isHandled = false
            return nil
        }
        return finish(code: &code, extraLocals: extraLocals)
    }

    private static func emittedTimeReflectionAndAtomicBody(
        _ name: String,
        _ code: inout WasmCode,
        argumentCount: Int,
        context ctx: WasmModuleContext,
        failureReason: inout WasmStubReason,
        isHandled: inout Bool
    ) -> WasmFunctionBody? {
        let extraLocals: Int
        switch name {
        case "kk_instant_from_epoch_seconds":
            extraLocals = 3
            emitInstantFromEpochSecondsBody(&code, ctx: ctx)
        case "kk_instant_from_epoch_millis":
            extraLocals = 0
            emitInstantFromEpochMillisBody(&code, ctx: ctx)
        case "kk_instant_compare":
            extraLocals = 0
            emitInstantCompareBody(&code, ctx: ctx)
        case "kk_instant_until":
            extraLocals = 2
            emitInstantUntilBody(&code, ctx: ctx)
        case "kk_instant_plus_duration", "kk_instant_minus_duration":
            extraLocals = 1
            emitInstantDurationBody(&code, ctx: ctx, subtract: name == "kk_instant_minus_duration")
        case "kk_instant_is_distant_past", "kk_instant_is_distant_future":
            extraLocals = 0
            emitInstantDistantPredicateBody(
                &code, ctx: ctx, distantPast: name == "kk_instant_is_distant_past"
            )
        case "$__kk_wasm_clock_timestamp":
            guard let clockImport = ctx.clockTimeGetImport, argumentCount == 1 else {
                failureReason = argumentCount != 1 ? .invalidArity : ctx.unavailableHostReason
                return nil
            }
            extraLocals = 0
            // WASI hosts may reject an unaligned pointer to the u64 timestamp.
            let storage = ctx.dataOffset(for: Array(repeating: 0, count: 15))
            let address = Int32(truncatingIfNeeded: (storage + 7) & ~7)
            code.localGet(0)
            code.op(WasmOpcode.i32WrapI64)
            code.i64Const(1)
            code.i32Const(address)
            code.call(clockImport)
            code.openIf()
            code.op(WasmOpcode.unreachable)
            code.end()
            code.i32Const(address)
            code.i64Load(offset: 0)
        case "$__kk_wasm_monotonic_now":
            guard argumentCount == 0 else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 1
            if let clock = ctx.jsClockImports[.monotonic] {
                code.call(clock)
            } else if ctx.clockTimeGetImport != nil {
                code.i64Const(1)
                emitHelperCall(&code, ctx: ctx, "$__kk_wasm_clock_timestamp", 1)
            } else {
                failureReason = ctx.unavailableHostReason
                return nil
            }
            code.localTee(0)
            code.i64Const(Int64.max)
            code.op(WasmOpcode.i64GtU)
            code.openIf(result: .i64)
            code.i64Const(Int64.max)
            code.elseBranch()
            code.localGet(0)
            code.end()
        case "__kk_kclass_create":
            extraLocals = 2
            emitKClassCreateBody(&code, ctx: ctx)
        case "__kk_kclass_create_array":
            guard argumentCount == 3 else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 3
            emitKClassCreateArrayBody(&code, ctx: ctx)
        case "__kk_kclass_is_runtime":
            extraLocals = 0
            // Only genuine runtime KClass boxes use the reflection metadata
            // fast path. Nominal source KClass implementations must dispatch
            // their own members, not be mistaken for a runtime descriptor.
            emitBoxReceiverGuard(&code, ctx: ctx, typeID: L.kclassTypeID, minimumWords: 11, missing: 0)
            code.i64Const(1)
        case "__kk_kclass_isInstance":
            guard argumentCount == 2 else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 1
            emitKClassIsInstanceBody(&code, ctx: ctx)
        case "kk_typeof":
            extraLocals = 2
            emitKTypeOfBody(&code, ctx: ctx)
        case "__kk_ktypeprojection_create_checked":
            extraLocals = 4
            emitKTypeProjectionCheckedCreateBody(&code, ctx: ctx)
        case "__kk_ktype_create":
            extraLocals = 1
            emitKTypeCreateBody(&code, ctx: ctx)
        case "__kk_ktypeprojection_star":
            extraLocals = 1
            emitKTypeProjectionStarBody(&code, ctx: ctx)
        case "__kk_ktypeprojection_create":
            extraLocals = 1
            code.localGet(1)
            code.i64Const(-1)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            emitHelperCall(&code, ctx: ctx, "__kk_ktypeprojection_star", 0)
            code.op(WasmOpcode.return)
            code.end()
            emitSmallBoxBody(
                &code, ctx: ctx, typeID: L.ktypeProjectionTypeID, slots: 4,
                fields: [16: 0, 24: 1], boxLocal: argumentCount
            )
        case "__kk_ktypeprojection_get_type":
            extraLocals = 1
            emitKTypeProjectionTypeBody(&code, ctx: ctx)
        case "__kk_ktypeparameter_create":
            extraLocals = 2
            emitKTypeParameterCreateBody(&code, ctx: ctx)
        case _ where ktypeParameterNameGetters.contains(name) || name == "__kk_ktypeparameter_set_upper_bounds":
            guard argumentCount == (name == "__kk_ktypeparameter_set_upper_bounds" ? 2 : 1) else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 0
            emitKTypeParameterNameOrBoundsBody(&code, ctx: ctx, name: name)
        case "__kk_ktype_with_nullability":
            extraLocals = 2
            emitKTypeWithNullabilityBody(&code, ctx: ctx)
        case "__kk_ktype_is_runtime":
            extraLocals = 0
            // Distinguish the internal descriptor from ordinary source
            // implementations of KType, which retain virtual dispatch.
            emitBoxReceiverGuard(&code, ctx: ctx, typeID: L.ktypeTypeID, minimumWords: 5, missing: 0)
            code.i64Const(1)
        case "__kk_ktypeprojection_get_variance":
            extraLocals = 1
            emitKTypeProjectionVarianceBody(&code, ctx: ctx)
        case "__kk_ktype_component_descriptor":
            extraLocals = 0
            code.localGet(0)
            code.i64Const(64)
            emitHelperCall(&code, ctx: ctx, "$__kk_wasm_ktype_component", 2)
        case "$__kk_wasm_ktype_component":
            extraLocals = 4
            emitKTypeComponentBody(&code, ctx: ctx)
        case "__kk_kparameter_create_typed":
            extraLocals = 1
            emitSmallBoxBody(
                &code, ctx: ctx, typeID: L.kparameterTypeID, slots: 11,
                fields: [16: 0, 24: 1, 32: 2, 40: 3, 48: 4, 56: 5, 64: 6],
                boxLocal: argumentCount
            )
        case _ where kparameterMetadataGetters.contains(name):
            guard argumentCount == 1 else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 0
            emitKParameterMetadataGetterBody(&code, ctx: ctx, name: name)
        case "__kk_kparameter_set_type", "__kk_kparameter_get_type":
            extraLocals = 0
            emitKParameterReflectedTypeBody(&code, ctx: ctx, set: name == "__kk_kparameter_set_type")
        case "__kk_kparameter_set_array_component":
            extraLocals = 0
            emitStoreAt(&code, baseLocal: 0, byteOffset: 72, valueLocal: 1)
            code.i64Const(0)
        case "__kk_kproperty_stub_create":
            extraLocals = 1
            emitSmallBoxBody(
                &code, ctx: ctx, typeID: L.kpropertyStubTypeID, slots: 4,
                fields: [16: 0, 24: 1], boxLocal: argumentCount
            )
        case "__kk_kcallable_get_name":
            extraLocals = 1
            emitKCallableNameBody(&code, ctx: ctx)
        case "__kk_kcallable_is_runtime":
            extraLocals = 1
            emitKCallableRuntimePredicateBody(&code, ctx: ctx)
        case "kk_callable_ref_tag_kfunction", "kk_callable_ref_tag_kproperty":
            let isFunction = name == "kk_callable_ref_tag_kfunction"
            guard argumentCount == (isFunction ? 5 : 4) else { return nil }
            extraLocals = 0
            emitCallableModifierTagBody(&code, ctx: ctx, isFunction: isFunction)
        case "__kk_kfunction_create":
            extraLocals = 1
            emitSmallBoxBody(
                &code, ctx: ctx, typeID: L.kfunctionTypeID, slots: 8,
                fields: [16: 0, 24: 1, 32: 2, 40: 3, 48: 4, 56: 5],
                boxLocal: argumentCount
            )
        case "__kk_kconstructor_create":
            extraLocals = 1
            emitKConstructorCreateBody(&code, ctx: ctx)
        case "__kk_kconstructor_set_jvm_visibility":
            extraLocals = 0
            emitStoreAt(&code, baseLocal: 0, byteOffset: 56, valueLocal: 1)
            code.i64Const(0)
        case "__kk_kconstructor_set_parameter_type":
            extraLocals = 0
            emitKConstructorSetParameterTypeBody(&code, ctx: ctx)
        case "__kk_kclass_object_instance":
            guard argumentCount == 1 else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 2
            emitKClassObjectInstanceBody(&code, ctx: ctx)
        case "__kk_kclass_nested_classes", "__kk_kclass_sealed_subclasses":
            guard argumentCount == 1 else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 6
            emitKClassListBody(&code, ctx: ctx, sealed: name == "__kk_kclass_sealed_subclasses")
        case "__kk_kclass_register_nested_class", "__kk_kclass_register_sealed_subclass":
            if argumentCount == 3 {
                extraLocals = 2
                emitRegisterKClassListEntryBody(&code, ctx: ctx, sealed: name == "__kk_kclass_register_sealed_subclass")
            } else {
                extraLocals = 0
                emitTokenRegisterBody(&code, ctx: ctx, kind: name == "__kk_kclass_register_sealed_subclass" ? 3 : 4, argumentCount: argumentCount)
            }
        case "__kk_kclass_companion_object":
            guard argumentCount == 1 else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 1
            emitKClassCompanionObjectBody(&code, ctx: ctx)
        case "__kk_kclass_register_cast_name":
            guard argumentCount == 2 else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 1
            emitKClassCastNameRegistrationBody(&code, ctx: ctx)
        case "$__kk_wasm_registered_cast_name":
            extraLocals = 1
            emitRegisteredKClassCastNameBody(&code, ctx: ctx)
        case "$__kk_wasm_cast_qualified_name":
            extraLocals = 1
            emitWasmCastQualifiedNameBody(&code, ctx: ctx)
        case "__kk_kclass_register_member":
            extraLocals = 0
            emitOwnerRegisterBody(&code, ctx: ctx, kind: 13)
        case "__kk_kclass_register_member_extension":
            extraLocals = 0
            emitOwnerRegisterBody(&code, ctx: ctx, kind: 17)
        case "kk_enum_box_ordinal":
            extraLocals = 3
            emitEnumBoxOrdinalBody(&code, ctx: ctx)
        case "__kk_enum_register_values":
            extraLocals = 1
            emitEnumRegisterValuesBody(&code, ctx: ctx)
        case "__kk_enum_values_for_token":
            extraLocals = 1
            emitEnumValuesForTokenBody(&code, ctx: ctx)
        case "__kk_enum_make_values_array":
            extraLocals = 3
            emitEnumMakeValuesArrayBody(&code, ctx: ctx)
        case "__kk_enum_entries_from_array":
            extraLocals = 2
            emitEnumEntriesFromArrayBody(&code, ctx: ctx)
        case "__kk_enum_make_entries_list_cached":
            extraLocals = 4
            emitEnumMakeEntriesListCachedBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "kk_enum_valueOf_throw":
            extraLocals = 0
            emitLiteralString(&code, ctx: ctx, "No enum constant ")
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
            emitHelperCall(&code, ctx: ctx, "__kk_illegal_argument_exception_new_message", 1)
            code.globalSet(ctx.thrownGlobal)
            code.i64Const(0)
        case "__kk_kproperty_stub_create_local":
            extraLocals = 1
            emitSmallBoxBody(
                &code, ctx: ctx, typeID: L.kpropertyStubTypeID, slots: 6,
                fields: [16: 0, 24: 1, 40: 3], boxLocal: argumentCount
            )
            emitStoreAtConst(&code, baseLocal: argumentCount, byteOffset: 32, value: 1)
        case "__kk_kproperty_stub_create_member":
            extraLocals = 1
            emitSmallBoxBody(
                &code, ctx: ctx, typeID: L.kpropertyStubTypeID, slots: 6,
                fields: [16: 0, 24: 1, 40: 3], boxLocal: argumentCount
            )
        case "kk_object_register_any_to_string":
            extraLocals = 1
            emitObjectOverrideRegisterBody(&code, ctx: ctx, slotOffset: 24)
        case "kk_object_register_equals_override":
            extraLocals = 1
            emitObjectOverrideRegisterBody(&code, ctx: ctx, slotOffset: 32)
        case "kk_object_register_hashcode_override":
            extraLocals = 1
            emitObjectOverrideRegisterBody(&code, ctx: ctx, slotOffset: 40)
        case "kk_value_class_register_any_to_string":
            extraLocals = 1
            emitObjectOverrideRegisterBody(&code, ctx: ctx, slotOffset: 32)
        case "kk_runtime_register_data_class":
            extraLocals = 2
            emitDataClassRegisterBody(&code, ctx: ctx, argumentCount: argumentCount, withMask: false)
        case "kk_runtime_register_data_class_fields":
            extraLocals = 2
            emitDataClassRegisterBody(&code, ctx: ctx, argumentCount: argumentCount, withMask: true)
        case "kk_bitwise_and", "kk_bitwise_or", "kk_bitwise_xor":
            extraLocals = 0
            code.localGet(0)
            code.localGet(1)
            let opcode = switch name {
            case "kk_bitwise_and": WasmOpcode.i64And
            case "kk_bitwise_or": WasmOpcode.i64Or
            default: WasmOpcode.i64Xor
            }
            code.op(opcode)
        case "__kk_string_builder_new_from_string_flat":
            extraLocals = 1
            emitStringBuilderNewBody(&code, ctx: ctx, withInitial: true)
        case "__kk_string_builder_append_obj":
            extraLocals = 1
            emitStringBuilderAppendObjBody(&code, ctx: ctx)
        case "__kk_string_builder_toString":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        case "kk_atomic_ref_array_of":
            extraLocals = 2
            emitAtomicReferenceArrayOfBody(&code, ctx: ctx)
        case "kk_atomic_ref_array_new":
            extraLocals = 2
            emitAtomicArrayNewBody(&code, ctx: ctx, word: .reference)
        case "kk_atomic_ref_array_size",
             "kk_atomic_ref_array_loadAt",
             "kk_atomic_ref_array_storeAt",
             "kk_atomic_ref_array_exchangeAt":
            extraLocals = 3
            emitAtomicArrayAccessBody(&code, ctx: ctx, name: name, argumentCount: argumentCount, word: .reference)
        case "kk_atomic_long_array_create":
            extraLocals = 1
            emitAtomicArrayNewBody(&code, ctx: ctx, word: .int64)
        case "kk_atomic_long_array_size",
             "__kk_atomic_long_array_load",
             "__kk_atomic_long_array_store",
             "__kk_atomic_long_array_exchange",
             "__kk_atomic_long_array_compareAndExchange",
             "__kk_atomic_long_array_fetchAndAdd",
             "__kk_atomic_long_array_addAndFetch":
            extraLocals = 3
            emitAtomicArrayAccessBody(&code, ctx: ctx, name: name, argumentCount: argumentCount, word: .int64)
        case "kk_atomic_int_array_create":
            extraLocals = 1
            emitAtomicArrayNewBody(&code, ctx: ctx, word: .int32)
        case "kk_atomic_int_array_size",
             "__kk_atomic_int_array_load",
             "__kk_atomic_int_array_store",
             "__kk_atomic_int_array_exchange",
             "__kk_atomic_int_array_compareAndExchange",
             "__kk_atomic_int_array_fetchAndAdd",
             "__kk_atomic_int_array_addAndFetch":
            extraLocals = 3
            emitAtomicArrayAccessBody(&code, ctx: ctx, name: name, argumentCount: argumentCount, word: .int32)
        default:
            isHandled = false
            return nil
        }
        return finish(code: &code, extraLocals: extraLocals)
    }

    private static func emittedLazyResultAndRangeBody(
        _ name: String,
        _ code: inout WasmCode,
        argumentCount: Int,
        context ctx: WasmModuleContext,
        failureReason: inout WasmStubReason,
        isHandled: inout Bool
    ) -> WasmFunctionBody? {
        let extraLocals: Int
        switch name {
        case "kk_lazy_new":
            if argumentCount >= 6 {
                extraLocals = 0
                for (argIdx, off) in [16, 24, 32, 40, 48].enumerated() {
                    emitStoreAt(
                        &code, baseLocal: 0, byteOffset: Int64(off),
                        valueLocal: argIdx + 1
                    )
                }
                code.localGet(0)
            } else {
                extraLocals = 1
                emitLazyFactoryBoxBody(&code, ctx: ctx, boxLocal: argumentCount)
                emitStoreAt(&code, baseLocal: argumentCount, byteOffset: 16,
                            valueLocal: argumentCount - 1)
                code.localGet(argumentCount)
            }
        case "kk_lazy_get_value":
            extraLocals = 1
            emitLoadAt(&code, baseLocal: 0, byteOffset: 48)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            emitHelperCall(&code, ctx: ctx, "kk_function_invoke_0", 1)
            code.localSet(argumentCount)
            // Failed initializers are retried on the next read. Preserve the
            // thrown channel and leave both cache fields unchanged.
            code.globalGet(ctx.thrownGlobal)
            code.i64Truthy()
            code.returnIf(0)
            emitStoreAt(&code, baseLocal: 0, byteOffset: 40, valueLocal: argumentCount)
            emitStoreAtConst(&code, baseLocal: 0, byteOffset: 48, value: 1)
            code.end()
            emitLoadAt(&code, baseLocal: 0, byteOffset: 40)
        case "kk_lazy_of":
            extraLocals = 1
            emitLazyFactoryBoxBody(&code, ctx: ctx, boxLocal: argumentCount)
            emitStoreAt(&code, baseLocal: argumentCount, byteOffset: 40, valueLocal: 0)
            emitStoreAtConst(&code, baseLocal: argumentCount, byteOffset: 48, value: 1)
            code.localGet(argumentCount)
        case "kk_lazy_is_initialized":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: 48)
        // `Result` box `{isSuccess@16, value@24, exception@32}` carrying the
        // nominal `kotlin.Result` type so `is Result` resolves.
        case "kk_runtime_result_success", "kk_runtime_result_failure":
            extraLocals = 1
            let success = name.hasSuffix("success")
            code.i64Const(5)
            code.i64Const(Self.stableNominalTypeID("kotlin.Result"))
            emitHelperCall(&code, ctx: ctx, "kk_object_new", 2)
            code.localSet(argumentCount)
            emitStoreAtConst(&code, baseLocal: argumentCount, byteOffset: 16,
                             value: success ? 1 : 0)
            emitStoreAt(&code, baseLocal: argumentCount,
                        byteOffset: success ? 24 : 32, valueLocal: 0)
            code.localGet(argumentCount)
        case "kk_runtime_result_is_success":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        case "kk_runtime_result_is_failure":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.op(WasmOpcode.i64Eqz)
            code.i64ExtendFromComparison()
        case "kk_runtime_result_value_or_null":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.op(WasmOpcode.i64Eqz)
            code.openIf(result: .i64)
            code.i64Const(L.nullSentinel)
            code.elseBranch()
            emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
            code.end()
        case "kk_runtime_result_exception_or_null":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.op(WasmOpcode.i64Eqz)
            code.openIf(result: .i64)
            emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
            code.elseBranch()
            code.i64Const(L.nullSentinel)
            code.end()
        case "__kk_channel_result_create":
            guard argumentCount == 3 else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 1
            emitChannelResultCreateBody(&code, ctx: ctx)
        case _ where channelResultHelperArities[name] != nil:
            guard argumentCount == 1 else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 0
            emitChannelResultQueryBody(&code, ctx: ctx, name: name)
        case "__kk_job_is_runtime":
            extraLocals = 0
            // Only the actual runtime NonCancellable singleton is currently
            // represented. Nominal source Job implementations still dispatch
            // their own keys. A probe never allocates the singleton.
            let cached = ctx.module.addGlobal(initialValue: 0, name: "$__kk_non_cancellable_instance")
            code.globalGet(cached)
            code.i64Truthy()
            code.globalGet(cached)
            code.localGet(0)
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32And)
            code.i64ExtendFromComparison()
        case "__kk_semaphore_create":
            extraLocals = 1
            emitSemaphoreNewBody(&code, ctx: ctx)
        case "__kk_semaphore_availablePermits", "__kk_semaphore_tryAcquire", "kk_semaphore_release":
            extraLocals = 1
            emitSemaphoreAccessBody(&code, ctx: ctx, name: name)
        case "kk_runtime_result_get_or_throw":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
            code.globalSet(ctx.thrownGlobal)
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
            emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        case "kk_runtime_result_get_or_default":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.op(WasmOpcode.i64Eqz)
            code.openIf(result: .i64)
            code.localGet(1)
            code.elseBranch()
            emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
            code.end()
        case "kk_runtime_result_equals":
            extraLocals = 0
            code.localGet(0)
            code.localGet(1)
            code.op(WasmOpcode.i64Eq)
            code.openIf(result: .i64)
            code.i64Const(1)
            code.elseBranch()
            code.localGet(1)
            code.i64Const(L.dataStart)
            code.op(WasmOpcode.i64LtS)
            // Erased scalar words beyond the allocated heap are not Result
            // references. Check the full i64 before any wasm32 address wrap.
            code.localGet(1)
            code.globalGet(ctx.heapGlobal)
            code.op(WasmOpcode.i64GeU)
            code.op(WasmOpcode.i32Or)
            code.openIf(result: .i64)
            code.i64Const(0)
            code.elseBranch()
            emitLoadAt(&code, baseLocal: 1, byteOffset: L.typeIDOffset)
            code.i64Const(Self.stableNominalTypeID("kotlin.Result"))
            code.op(WasmOpcode.i64Ne)
            code.openIf(result: .i64)
            code.i64Const(0)
            code.elseBranch()
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            emitLoadAt(&code, baseLocal: 1, byteOffset: 16)
            code.op(WasmOpcode.i64Ne)
            code.openIf(result: .i64)
            code.i64Const(0)
            code.elseBranch()
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
            code.op(WasmOpcode.i64Eqz)
            code.openIf(result: .i64)
            emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
            emitLoadAt(&code, baseLocal: 1, byteOffset: 32)
            emitHelperCall(&code, ctx: ctx, "kk_structural_eq", 2)
            code.elseBranch()
            emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
            emitLoadAt(&code, baseLocal: 1, byteOffset: 24)
            emitHelperCall(&code, ctx: ctx, "kk_structural_eq", 2)
            code.end()
            code.end()
            code.end()
            code.end()
            code.end()
        case "kk_runtime_result_run_catching":
            // (fnPtr, closureRaw) — the only stdlib caller is
            // `Result.Companion.failure`, which wraps `e` in a `{ throw e }`
            // thunk. The synthesized thunk adapter lives in the stdlib
            // module and is unreachable from wasm, so decode the env slot
            // directly: boxed envs carry the throwable in array slot 2
            // (byte 16), while raw closureRaw values and objects with a real
            // typeID are the throwable itself.
            extraLocals = 0
            code.localGet(1)
            code.i64Const(L.dataStart)
            code.op(WasmOpcode.i64LtS)
            code.openIf(result: .i64)
            code.localGet(1)
            code.elseBranch()
            emitLoadAt(&code, baseLocal: 1, byteOffset: L.typeIDOffset)
            code.op(WasmOpcode.i64Eqz)
            code.openIf(result: .i64)
            emitLoadAt(&code, baseLocal: 1, byteOffset: 16)
            code.elseBranch()
            code.localGet(1)
            code.end()
            code.end()
            emitHelperCall(&code, ctx: ctx, "kk_runtime_result_failure", 1)
        case "__kk_map_iterator", "__kk_mutable_map_iterator":
            extraLocals = 1
            emitMapIteratorBody(&code, ctx: ctx, name: name, argumentCount: argumentCount)
        case "__kk_map_iterator_hasNext", "__kk_mutable_map_iterator_hasNext":
            extraLocals = 1
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listArrayOffset)
            code.localSet(argumentCount)
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
            emitLoadAt(&code, baseLocal: argumentCount, byteOffset: L.mapCountOffset)
            code.op(WasmOpcode.i64LtS)
            code.i64ExtendFromComparison()
        case "__kk_map_iterator_next", "__kk_mutable_map_iterator_next":
            extraLocals = 4
            emitMapIteratorNextBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_map_entry":
            extraLocals = 1
            emitMapEntryNewBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "kk_iterator_hasNext":
            extraLocals = 1
            emitGenericIteratorDispatch(&code, ctx: ctx, methodSlot: 0)
        case "kk_iterator_next":
            extraLocals = 1
            emitGenericIteratorDispatch(&code, ctx: ctx, methodSlot: 1)
        case "__kk_double_rangeTo", "__kk_double_rangeUntil",
             "__kk_float_rangeTo", "__kk_float_rangeUntil":
            extraLocals = 1
            emitFloatingRangeConstructor(
                &code, ctx: ctx, argumentCount: argumentCount,
                wide: name.contains("double"), exclusive: name.hasSuffix("Until")
            )
        case "__kk_double_range_start", "__kk_double_range_endInclusive",
             "__kk_float_range_start", "__kk_float_range_endInclusive",
             "__kk_double_range_contains", "__kk_float_range_contains",
             "__kk_double_range_isEmpty", "__kk_float_range_isEmpty",
             "__kk_double_range_lessThanOrEquals", "__kk_float_range_lessThanOrEquals",
             "__kk_floating_range_endpoint_or_null", "__kk_floating_range_contains_or_null",
             "__kk_floating_range_isEmpty_or_null", "__kk_floating_range_lessThanOrEquals_or_null":
            extraLocals = 2
            emitFloatingRangeQuery(&code, ctx: ctx, name: name, argumentCount: argumentCount)
        case "__kk_op_rangeTo", "__kk_long_rangeTo", "__kk_char_rangeTo",
             "__kk_uint_rangeTo", "__kk_ulong_rangeTo":
            extraLocals = 1
            emitRangeBoxBody(
                &code, ctx: ctx,
                typeID: Self.rangeBoxTypeID(for: name),
                objectLocal: argumentCount,
                intRange: name == "__kk_op_rangeTo",
                unsignedBounds: name == "__kk_uint_rangeTo" || name == "__kk_ulong_rangeTo",
                emitFirst: { $0.localGet(0) },
                emitLast: { $0.localGet(1) },
                emitStep: { $0.i64Const(1) }
            )
        case "__kk_op_rangeUntil", "__kk_long_rangeUntil", "__kk_char_rangeUntil":
            extraLocals = 1
            let minimum: Int64 = name == "__kk_long_rangeUntil" ? Int64.min
                : name == "__kk_char_rangeUntil" ? 0 : Int64(Int32.min)
            code.localGet(1)
            code.i64Const(minimum)
            code.op(WasmOpcode.i64LeS)
            code.openIf()
            // Kotlin returns the canonical signed EMPTY (1..0) at the
            // minimum exclusive endpoint, irrespective of the start.
            code.i64Const(1)
            code.localSet(0)
            code.i64Const(0)
            code.localSet(1)
            code.elseBranch()
            code.localGet(1)
            code.i64Const(1)
            code.op(WasmOpcode.i64Sub)
            code.localSet(1)
            code.end()
            emitRangeBoxBody(
                &code, ctx: ctx,
                typeID: Self.rangeBoxTypeID(for: name),
                objectLocal: argumentCount,
                intRange: name == "__kk_op_rangeUntil",
                emitFirst: { $0.localGet(0) },
                emitLast: { $0.localGet(1) },
                emitStep: { $0.i64Const(1) }
            )
        case "__kk_uint_rangeUntil", "__kk_op_ulong_rangeUntil":
            extraLocals = 1
            code.localGet(1)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.i64Const(name == "__kk_uint_rangeUntil" ? Int64(UInt32.max) : -1)
            code.localSet(0)
            code.elseBranch()
            code.localGet(1)
            code.i64Const(1)
            code.op(WasmOpcode.i64Sub)
            code.localSet(1)
            code.end()
            emitRangeBoxBody(
                &code, ctx: ctx,
                typeID: Self.rangeBoxTypeID(for: name),
                objectLocal: argumentCount,
                unsignedBounds: true,
                emitFirst: { $0.localGet(0) },
                emitLast: { $0.localGet(1) },
                emitStep: { $0.i64Const(1) }
            )
        case "__kk_op_downTo", "__kk_uint_downTo", "__kk_ulong_downTo":
            extraLocals = 1
            emitRangeBoxBody(
                &code, ctx: ctx,
                typeID: Self.rangeBoxTypeID(for: name),
                objectLocal: argumentCount,
                unsignedBounds: name != "__kk_op_downTo",
                emitFirst: { $0.localGet(0) },
                emitLast: { $0.localGet(1) },
                emitStep: { $0.i64Const(-1) }
            )
        case "__kk_op_step", "__kk_char_range_step", "__kk_uint_step", "__kk_ulong_step":
            extraLocals = 3
            emitRangeStepBody(
                &code, ctx: ctx, name: name, argumentCount: argumentCount,
                unsignedBounds: name == "__kk_uint_step" || name == "__kk_ulong_step"
            )
        case "__kk_int_progression_fromClosedRange",
             "__kk_long_progression_fromClosedRange",
             "__kk_char_progression_fromClosedRange":
            extraLocals = 1
            emitRangeBoxBody(
                &code, ctx: ctx,
                typeID: Self.rangeBoxTypeID(for: name),
                objectLocal: argumentCount,
                emitFirst: { $0.localGet(0) },
                emitLast: { $0.localGet(1) },
                emitStep: { $0.localGet(2) }
            )
        case "__kk_uint_progression_fromClosedRange", "__kk_ulong_progression_fromClosedRange":
            extraLocals = 2
            emitUnsignedProgressionFromClosedRangeBody(
                &code, ctx: ctx, name: name, argumentCount: argumentCount
            )
        case "__kk_int_range_induction_le":
            extraLocals = 0
            code.localGet(0)
            code.localGet(1)
            code.op(WasmOpcode.i64LeS)
            code.i64ExtendFromComparison()
        case "__kk_int_range_induction_add":
            extraLocals = 0
            code.localGet(0)
            code.localGet(1)
            code.op(WasmOpcode.i64Add)
        case "__kk_range_first":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: 16)
        case "__kk_range_last":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: 24)
        case "__kk_range_step", "__kk_long_range_step", "__kk_uint_range_step", "__kk_ulong_range_step":
            extraLocals = 0
            emitLoadAt(&code, baseLocal: 0, byteOffset: 32)
        case "__kk_range_for_in_iterator", "__kk_uint_range_iterator", "__kk_ulong_range_iterator":
            extraLocals = 1
            emitRangeForInIteratorBody(
                &code, ctx: ctx, argumentCount: argumentCount,
                unsignedBounds: name != "__kk_range_for_in_iterator"
            )
        case "__kk_range_for_in_hasNext", "__kk_uint_range_hasNext", "__kk_ulong_range_hasNext":
            extraLocals = 0
            emitRangeHasNextExpr(&code, unsignedBounds: name != "__kk_range_for_in_hasNext")
            code.i64ExtendFromComparison()
        case "__kk_range_for_in_next", "__kk_uint_range_next", "__kk_ulong_range_next":
            extraLocals = 2
            emitRangeForInNextBody(
                &code, argumentCount: argumentCount, unsignedBounds: name != "__kk_range_for_in_next"
            )
        case "__kk_range_to_list":
            extraLocals = 7
            emitRangeToListBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_range_count":
            extraLocals = 0
            emitRangeCountBody(&code)
        case "__kk_range_endExclusive":
            extraLocals = 2
            emitRangeEndExclusiveBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_range_isEmpty":
            extraLocals = 0
            emitRangeIsEmptyBody(&code)
        case "__kk_range_sum":
            extraLocals = 3
            emitRangeSumBody(&code)
        case "__kk_range_reversed":
            extraLocals = 2
            emitRangeReversedBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_int_range_box_or_null":
            extraLocals = 0
            emitIntRangeBoxProbe(&code, ctx: ctx)
        case "__kk_range_contains":
            extraLocals = 0
            emitRangeContainsBody(&code)
        case "__kk_list_index_of":
            extraLocals = 4
            emitViewStaleCheck(&code, ctx: ctx, thrownReturn: -1)
            emitListIndexOfBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_list_lastIndexOf", "__kk_list_last_index_of":
            extraLocals = 4
            emitViewStaleCheck(&code, ctx: ctx, thrownReturn: -1)
            emitListLastIndexOfBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_list_first":
            extraLocals = 0
            code.localGet(0)
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "__kk_list_get", 2)
        case "__kk_list_last":
            extraLocals = 0
            code.localGet(0)
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
            code.i64Const(1)
            code.op(WasmOpcode.i64Sub)
            emitHelperCall(&code, ctx: ctx, "__kk_list_get", 2)
        case "kk_list_is_empty", "__kk_list_is_empty", "__kk_set_is_empty":
            extraLocals = 0
            emitViewStaleCheck(&code, ctx: ctx, thrownReturn: 0)
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.listCountOffset)
            code.op(WasmOpcode.i64Eqz)
            code.i64ExtendFromComparison()
        case "__kk_string_joinToString":
            extraLocals = 6
            emitJoinToStringBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_array_component_type":
            extraLocals = 1
            emitArrayComponentTypeBody(&code, ctx: ctx)
        case "__kk_array_tag_component":
            extraLocals = 0
            emitArrayTagComponentBody(&code, ctx: ctx)
        case "__kk_array_component_element":
            extraLocals = 0
            emitArrayComponentElementBody(&code, ctx: ctx)
        case "$__kk_wasm_array_component_assignable":
            extraLocals = 2
            emitArrayComponentAssignableBody(&code, ctx: ctx)
        case let name where name.hasPrefix("kk_function_create_"):
            guard let arity = Int(name.dropFirst("kk_function_create_".count)),
                  (0...6).contains(arity)
            else { return nil }
            extraLocals = 1
            emitFunctionCreateBody(&code, ctx: ctx, arity: arity)
        case "__kk_auto_closeable_create", "__kk_closeable_create":
            extraLocals = 1
            emitCloseableFactoryBody(&code, ctx: ctx, closeable: name == "__kk_closeable_create")
        case "$__kk_wasm_factory_close":
            extraLocals = 1
            emitCloseableFactoryCloseBody(&code, ctx: ctx)
        case let name where RuntimeFunctionInvocation.byName[name] != nil:
            guard let invocation = RuntimeFunctionInvocation.byName[name], invocation.supportsWasm else { return nil }
            extraLocals = 3
            emitFunctionInvokeBody(&code, ctx: ctx, valueArity: invocation.arity)
        case "kk_function_value_fn_ptr":
            extraLocals = 3
            emitFunctionValueResolveBody(&code, ctx: ctx, wantClosure: false)
        case "kk_function_value_closure_raw":
            extraLocals = 3
            emitFunctionValueResolveBody(&code, ctx: ctx, wantClosure: true)
        case "kk_function_value_tag_arity",
             "__kk_function_copy_description",
             "__kk_function_value_set_forwarded_identity",
             "__kk_function_set_enclosing_class":
            extraLocals = 0
            code.i64Const(0)
        case "__kk_function_set_description":
            // only our own function-value box has the @40 slot. The argument
            // may be a raw funcref index rather than a heap box — only touch
            // the header when the pointer actually reaches heap memory.
            extraLocals = 0
            code.localGet(0)
            code.globalGet(ctx.dataEndGlobal)
            code.op(WasmOpcode.i64GeU)
            code.openIf()
            emitLoadAt(&code, baseLocal: 0, byteOffset: L.typeIDOffset)
            code.i64Const(L.functionValueTypeID)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            emitStoreAt(&code, baseLocal: 0, byteOffset: L.functionDescOffset, valueLocal: 1)
            code.end()
            code.end()
            code.i64Const(0)
        case "kk_iterable_iterator":
            extraLocals = 1
            emitIterableIteratorBody(&code, ctx: ctx)
        case "__kk_collection_size", "__kk_collection_size_checked", "__kk_collection_isEmpty_checked":
            extraLocals = 2
            emitCollectionSizeOrEmptyBody(&code, ctx: ctx, isEmpty: name == "__kk_collection_isEmpty_checked")
        case "kk_char_code":
            // The Wasm Char ABI carries a raw UTF-16 unit even through its
            // primitive boxing lane. No text decoding or heap read is needed.
            extraLocals = 0
            code.localGet(0)
        case "kk_string_from_flat", "kk_string_to_flat":
            // Flat string aggregates already carry the boxed-handle layout on
            // wasm — `{typeID@-16, data@0, len@8, byteLen@16}` — so the
            // canonical-box contract collapses to identity (native dedups
            // through the flat registry, unobservable here).
            extraLocals = 0
            code.localGet(0)
        case "kk_op_notnull":
            extraLocals = 0
            code.localGet(0)
            code.i64Const(L.nullSentinel)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.i64Const(L.nullSentinel)
            emitThrow(&code, ctx: ctx, ctorName: "__kk_null_pointer_exception_new")
            code.end()
            code.localGet(0)
        case "kk_op_notnull_msg":
            extraLocals = 0
            code.localGet(0)
            code.i64Const(L.nullSentinel)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.localGet(1)
            emitThrow(&code, ctx: ctx, ctorName: "__kk_null_pointer_exception_new_message")
            code.end()
            code.localGet(0)
        case "kk_op_elvis":
            extraLocals = 0
            code.localGet(0)
            code.i64Const(L.nullSentinel)
            code.op(WasmOpcode.i64Eq)
            code.openIf(result: .i64)
            code.localGet(1)
            code.elseBranch()
            code.localGet(0)
            code.end()
        default:
            isHandled = false
            return nil
        }
        return finish(code: &code, extraLocals: extraLocals)
    }

    private static func emittedNumericBody(
        _ name: String,
        _ code: inout WasmCode,
        argumentCount: Int,
        context ctx: WasmModuleContext,
        failureReason: inout WasmStubReason,
        isHandled: inout Bool
    ) -> WasmFunctionBody? {
        let extraLocals: Int
        switch name {
        case "__kk_wasm_box_uint", "__kk_wasm_box_ubyte", "__kk_wasm_box_ushort",
             "__kk_wasm_box_byte", "__kk_wasm_box_short", "__kk_wasm_box_int",
             "__kk_wasm_box_bool", "__kk_wasm_box_char", "__kk_wasm_box_unit":
            extraLocals = 2
            emitScalarBoxBody(&code, ctx: ctx, helper: name)
        case "__kk_wasm_unbox_int", "__kk_wasm_unbox_bool", "__kk_wasm_unbox_char":
            extraLocals = 0
            emitScalarUnboxBody(&code, ctx: ctx)
        case "__kk_wasm_scalar_kind":
            extraLocals = 0
            emitScalarKindBody(&code, ctx: ctx)
        case "__kk_wasm_narrow_kind":
            extraLocals = 0
            emitNarrowKindBody(&code, ctx: ctx)
        case "__kk_wasm_box_double", "__kk_wasm_box_double_nullable",
             "__kk_wasm_box_float", "__kk_wasm_box_float_raw", "__kk_wasm_box_double_raw":
            extraLocals = 1
            emitNumericBoxBody(
                &code, ctx: ctx,
                typeID: name.contains("float")
                    ? Self.stableNominalTypeID("kotlin.Float")
                    : Self.stableNominalTypeID("kotlin.Double"),
                nullable: name.hasSuffix("_nullable") || name.contains("float"),
                raw: name.hasSuffix("_raw")
            )
        case "__kk_wasm_box_long", "__kk_wasm_box_ulong",
             "__kk_wasm_box_long_raw", "__kk_wasm_box_ulong_raw",
             "__kk_wasm_box_long_nullable", "__kk_wasm_box_ulong_nullable":
            extraLocals = 2
            emitNumericBoxBody(
                &code, ctx: ctx,
                typeID: Self.stableNominalTypeID(name.contains("ulong") ? "kotlin.ULong" : "kotlin.Long"),
                nullable: name.hasSuffix("_nullable"),
                raw: name.hasSuffix("_raw")
            )
        case "__kk_wasm_box_long_sentinel", "__kk_wasm_box_ulong_sentinel":
            extraLocals = 1
            emitNonNullSentinelBoxBody(
                &code, ctx: ctx,
                typeID: Self.stableNominalTypeID(
                    name.contains("ulong") ? "kotlin.ULong" : "kotlin.Long"
                )
            )
        case "__kk_wasm_unbox_double", "__kk_wasm_unbox_float":
            extraLocals = 0
            emitNumericUnboxBody(
                &code, ctx: ctx,
                typeID: name.contains("float")
                    ? Self.stableNominalTypeID("kotlin.Float")
                    : Self.stableNominalTypeID("kotlin.Double")
            )
        case "__kk_wasm_unbox_long", "__kk_wasm_unbox_ulong":
            extraLocals = 0
            emitNumericUnboxBody(
                &code, ctx: ctx,
                typeID: Self.stableNominalTypeID(
                    name.contains("ulong") ? "kotlin.ULong" : "kotlin.Long"
                )
            )
        case "__kk_float_roundToInt", "__kk_float_roundToLong",
             "__kk_double_roundToInt", "__kk_double_roundToLong":
            extraLocals = 2
            emitRoundToInteger(
                &code, ctx: ctx, isFloat: name.hasPrefix("__kk_float_"),
                wide: name.hasSuffix("Long")
            )
        case "__kk_double_to_int":
            extraLocals = 0
            code.localGet(0)
            code.op(WasmOpcode.f64ReinterpretI64)
            code.truncSat(WasmOpcode.i32TruncSatF64S)
            code.op(WasmOpcode.i64ExtendI32S)
        case "__kk_double_to_long":
            extraLocals = 0
            code.localGet(0)
            code.op(WasmOpcode.f64ReinterpretI64)
            code.truncSat(WasmOpcode.i64TruncSatF64S)
        case "__kk_float_to_int":
            extraLocals = 0
            code.localGet(0)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.f32ReinterpretI32)
            code.truncSat(WasmOpcode.i32TruncSatF32S)
            code.op(WasmOpcode.i64ExtendI32S)
        case "__kk_float_to_long":
            extraLocals = 0
            code.localGet(0)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.f32ReinterpretI32)
            code.truncSat(WasmOpcode.i64TruncSatF32S)
        case "__kk_wasm_prim_array_sum_uint":
            extraLocals = 0
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_prim_array_sum_int", 1)
            // Kotlin UInt sums wrap to 32 bits and carry a zero-extended word.
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i64ExtendI32U)
        case "kk_int_to_double", "kk_int_to_double_bits":
            extraLocals = 0
            code.localGet(0)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.f64ConvertI32S)
            code.op(WasmOpcode.i64ReinterpretF64)
        case "kk_primitive_identity", "__kk_identity":
            // Native ABI is a raw Int identity. Preserve the complete
            // carrier bits, including signed/unsigned and floating payloads,
            // for callable-reference adapters that still use this bridge.
            extraLocals = 0
            code.localGet(0)
        case "kk_char_toDouble", "kk_long_to_double":
            // Native bridge converts the raw UTF-16 code unit to Double.
            // Keep the i64 bit-pattern ABI rather than returning an integer.
            extraLocals = 0
            code.localGet(0)
            code.op(WasmOpcode.f64ConvertI64S)
            code.op(WasmOpcode.i64ReinterpretF64)
        case "kk_int_to_float", "kk_int_to_float_bits":
            extraLocals = 0
            code.localGet(0)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.f32ConvertI32S)
            code.op(WasmOpcode.i32ReinterpretF32)
            code.op(WasmOpcode.i64ExtendI32U)
        case "kk_long_to_float":
            extraLocals = 0
            code.localGet(0)
            code.op(WasmOpcode.f32ConvertI64S)
            code.op(WasmOpcode.i32ReinterpretF32)
            code.op(WasmOpcode.i64ExtendI32U)
        case "kk_double_to_float":
            extraLocals = 0
            code.localGet(0)
            code.op(WasmOpcode.f64ReinterpretI64)
            code.op(WasmOpcode.f32DemoteF64)
            code.op(WasmOpcode.i32ReinterpretF32)
            code.op(WasmOpcode.i64ExtendI32U)
        case "kk_float_to_double", "__kk_float_to_double_bits":
            extraLocals = 0
            code.localGet(0)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.f32ReinterpretI32)
            code.op(WasmOpcode.f64PromoteF32)
            code.op(WasmOpcode.i64ReinterpretF64)
        case "__kk_math_fma_float":
            extraLocals = 5
            emitFloatFmaBody(&code, localBase: argumentCount)
        case "kk_double_to_bits", "kk_bits_to_double", "__kk_double_toRawBits", "__kk_double_fromBits":
            extraLocals = 0
            code.localGet(0)
        case "__kk_math_ceil", "__kk_math_floor", "__kk_math_round", "__kk_math_truncate":
            extraLocals = 0
            let opcode = switch name {
            case "__kk_math_ceil": WasmOpcode.f64Ceil
            case "__kk_math_floor": WasmOpcode.f64Floor
            case "__kk_math_round": WasmOpcode.f64Nearest
            default: WasmOpcode.f64Trunc
            }
            code.localGet(0)
            code.op(WasmOpcode.f64ReinterpretI64)
            code.op(opcode)
            code.op(WasmOpcode.i64ReinterpretF64)
        case "__kk_math_hypot":
            extraLocals = 13
            emitHypotBody(&code, firstLocal: argumentCount)
        case "__kk_math_nextTowards", "__kk_math_nextTowards_float":
            extraLocals = 0
            emitNextTowardsBody(&code, isFloat: name == "__kk_math_nextTowards_float")
        case "__kk_math_scalb", "__kk_math_scalb_float":
            extraLocals = 7
            emitScalbBody(&code, localBase: argumentCount, fractionBits: name == "__kk_math_scalb_float" ? 23 : 52)
        case "__kk_double_ulp", "__kk_float_ulp":
            extraLocals = 1
            emitUlpBody(&code, exponentLocal: argumentCount, fractionBits: name == "__kk_double_ulp" ? 52 : 23)
        case "__kk_double_toBits":
            extraLocals = 0
            code.localGet(0)
            code.i64Const(0x7FF0_0000_0000_0000)
            code.op(WasmOpcode.i64And)
            code.i64Const(0x7FF0_0000_0000_0000)
            code.op(WasmOpcode.i64Eq)
            code.localGet(0)
            code.i64Const(0x000F_FFFF_FFFF_FFFF)
            code.op(WasmOpcode.i64And)
            code.i64Const(0)
            code.op(WasmOpcode.i64Ne)
            code.op(WasmOpcode.i32And)
            code.openIf(result: .i64)
            code.i64Const(0x7FF8_0000_0000_0000)
            code.elseBranch()
            code.localGet(0)
            code.end()
        case "kk_float_to_bits", "kk_bits_to_float", "__kk_float_fromBits":
            extraLocals = 0
            code.localGet(0)
            code.i64Const(0xFFFF_FFFF)
            code.op(WasmOpcode.i64And)
        case "__kk_float_toRawBits":
            extraLocals = 0
            code.localGet(0)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i64ExtendI32S)
        case "__kk_float_toBits":
            extraLocals = 0
            code.localGet(0)
            code.i64Const(0x7F80_0000)
            code.op(WasmOpcode.i64And)
            code.i64Const(0x7F80_0000)
            code.op(WasmOpcode.i64Eq)
            code.localGet(0)
            code.i64Const(0x007F_FFFF)
            code.op(WasmOpcode.i64And)
            code.i64Const(0)
            code.op(WasmOpcode.i64Ne)
            code.op(WasmOpcode.i32And)
            code.openIf(result: .i64)
            code.i64Const(0x7FC0_0000)
            code.elseBranch()
            code.localGet(0)
            code.end()
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i64ExtendI32S)
        case "__kk_math_IEEErem":
            extraLocals = 4
            emitIEEEremainderBody(&code, firstLocal: argumentCount)
        case "$__kk_wasm_trunc_remainder":
            extraLocals = 3
            emitIEEEremainderBody(&code, firstLocal: argumentCount, nearest: false)
        case "kk_double_equals", "kk_float_equals",
             "kk_nullable_double_equals", "kk_nullable_float_equals":
            extraLocals = 2
            emitFpEqualsBody(&code, ctx: ctx, name: name)
        case "__kk_wasm_prim_array_sum_ubyte", "__kk_wasm_prim_array_sum_ushort":
            extraLocals = 4
            emitPrimArrayScanBody(&code, ctx: ctx,
                                  unsignedElementMask: name == "__kk_wasm_prim_array_sum_ubyte" ? 0xFF : 0xFFFF,
                                  mode: .sumInt, argumentCount: argumentCount)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i64ExtendI32U)
        case "__kk_wasm_expand":
            extraLocals = 7
            emitExpandBody(&code)
        case "__kk_wasm_cmp_decimal":
            extraLocals = 6
            emitCmpDecimalBody(&code)
        case "__kk_wasm_round_copy":
            extraLocals = 5
            emitRoundCopyBody(&code)
        case "__kk_wasm_fp_format":
            extraLocals = 6
            emitFpFormatBody(&code, ctx: ctx)
        case "__kk_wasm_render_decimal":
            extraLocals = 9
            emitRenderDecimalBody(&code, ctx: ctx)
        case "__kk_wasm_format_double", "__kk_wasm_format_float":
            extraLocals = 6
            emitFormatFpBody(&code, ctx: ctx, isFloat: name.hasSuffix("float"))
        default:
            isHandled = false
            return nil
        }
        return finish(code: &code, extraLocals: extraLocals)
    }

    private static func emittedStringAndCharBody(
        _ name: String,
        _ code: inout WasmCode,
        argumentCount: Int,
        context ctx: WasmModuleContext,
        failureReason: inout WasmStubReason,
        isHandled: inout Bool
    ) -> WasmFunctionBody? {
        let extraLocals: Int
        switch name {
        case "__kk_wasm_string_upper", "__kk_wasm_string_lower",
             "kk_string_lowercase", "kk_string_uppercase":
            extraLocals = 6
            // Source-backed case functions use the same ASCII implementation
            // as the existing wasm stdlib shims.
            emitStringCaseBody(&code, ctx: ctx, argumentCount: argumentCount,
                               upper: name == "__kk_wasm_string_upper" || name == "kk_string_uppercase")
        case "__kk_wasm_string_substring", "__kk_wasm_string_substring_to":
            extraLocals = 8
            emitStringUTF16SubstringBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "$__kk_wasm_console_printable_string":
            extraLocals = 8
            emitConsolePrintableStringBody(&code, ctx: ctx)
        case "__kk_string_codePointCount", "__kk_string_codePointCount_from",
             "__kk_string_codePointCount_range":
            extraLocals = 9
            emitStringCodePointCountBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "$__kk_wasm_string_utf16_step":
            extraLocals = 4
            emitStringUTF16StepBody(&code, ctx: ctx)
        case "$__kk_wasm_string_utf16_matches":
            extraLocals = 7
            emitStringUTF16MatchesBody(&code, ctx: ctx)
        case "$__kk_wasm_string_utf16_cursor":
            extraLocals = 5
            emitStringUTF16CursorBody(&code, ctx: ctx)
        case "$__kk_wasm_string_read_wtf8_scalar":
            extraLocals = 6
            emitStringReadWTF8ScalarBody(&code)
        case "$__kk_wasm_string_slice_bytes":
            extraLocals = 3
            emitStringByteSliceBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_string_repeat":
            extraLocals = 10
            emitStringRepeatBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_string_trim":
            extraLocals = 7
            emitStringTrimBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_string_trim_start", "__kk_wasm_string_trim_end":
            extraLocals = 7
            emitStringTrimBody(&code, ctx: ctx, argumentCount: argumentCount,
                               trimStart: name.hasSuffix("_start"),
                               trimEnd: name.hasSuffix("_end"))
        case "$__kk_wasm_string_index_of_bytes", "$__kk_wasm_string_index_of_bytes_char":
            extraLocals = 9
            emitStringIndexOfBody(&code, ctx: ctx, argumentCount: argumentCount,
                                  charNeedle: name.hasSuffix("_char"))
        case "$__kk_wasm_string_last_index_of_bytes":
            extraLocals = 9
            emitStringLastIndexOfBody(&code, ctx: ctx, argumentCount: argumentCount,
                                      hasStart: false, charNeedle: false)
        case "__kk_string_search_flat":
            // Authored String search uses the Wasm boxed String ABI and
            // UTF-16 positions; its last argument selects search direction.
            extraLocals = 0
            code.localGet(3)
            code.i64Truthy()
            code.openIf(result: .i64)
            for local in 0..<3 { code.localGet(local) }
            code.i64Const(0) // case-sensitive
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_string_last_index_of", 4)
            code.elseBranch()
            for local in 0..<3 { code.localGet(local) }
            code.i64Const(0)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_string_index_of", 4)
            code.end()
        case "__kk_wasm_string_index_of", "__kk_wasm_string_index_of_char":
            extraLocals = 5
            emitStringUTF16IndexBody(&code, ctx: ctx, argumentCount: argumentCount,
                                     backwards: false, hasStart: true, charNeedle: name.hasSuffix("_char"))
        case "__kk_wasm_string_last_index_of", "__kk_wasm_string_last_index_of_char",
             "__kk_wasm_string_last_index_of_nostart",
             "__kk_wasm_string_last_index_of_char_nostart":
            extraLocals = 5
            emitStringUTF16IndexBody(&code, ctx: ctx, argumentCount: argumentCount,
                                     backwards: true, hasStart: !name.hasSuffix("_nostart"),
                                     charNeedle: name.contains("_char"))
        case "__kk_wasm_string_contains", "__kk_wasm_string_contains_ic",
             "__kk_wasm_string_contains_char", "__kk_wasm_string_contains_char_ic":
            extraLocals = 0
            emitStringContainsBody(&code, ctx: ctx, name: name)
        case "__kk_wasm_string_starts_with", "__kk_wasm_string_starts_with_at",
             "__kk_wasm_string_ends_with", "__kk_wasm_string_ends_with_char",
             "__kk_wasm_string_starts_with_char":
            extraLocals = 1
            emitStringPrefixSuffixBody(&code, ctx: ctx, argumentCount: argumentCount, name: name)
        case "__kk_wasm_string_replace", "__kk_wasm_string_replace_char":
            extraLocals = 15
            emitStringReplaceBody(&code, ctx: ctx, argumentCount: argumentCount,
                                  charNeedles: name.hasSuffix("_char"))
        case "__kk_wasm_string_replace_first", "__kk_wasm_string_replace_first_char":
            extraLocals = 14
            if name.hasSuffix("_char") {
                emitStringReplaceFirstSurrogatePath(&code, ctx: ctx, argumentCount: argumentCount)
            }
            emitStringReplaceFirstBody(&code, ctx: ctx, argumentCount: argumentCount,
                                       charNeedles: name.hasSuffix("_char"))
        case "__kk_wasm_string_split",
             "__kk_string_split", "__kk_string_split_limit":
            extraLocals = 9
            emitStringSplitBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_string_capitalize", "__kk_wasm_string_decapitalize":
            extraLocals = 6
            emitStringCapitalizeBody(&code, ctx: ctx, argumentCount: argumentCount,
                                     upper: name == "__kk_wasm_string_capitalize")
        case "__kk_char_digit_value":
            extraLocals = 0
            emitCharDigitValueBody(&code)
        case "__kk_char_numeric_value":
            extraLocals = 5
            emitCharNumericValueBody(&code, ctx: ctx)
        case "kk_char_toIntOrNull", "kk_char_toDoubleOrNull":
            // The radix helper also recognizes Latin letters; the nullable
            // base-ten conversion accepts only decimal digits 0...9.
            extraLocals = 1
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "__kk_char_digit_value", 1)
            code.localTee(argumentCount)
            code.i64Const(10)
            code.op(WasmOpcode.i64LtU)
            code.openIf(result: .i64)
            code.localGet(argumentCount)
            if name == "kk_char_toDoubleOrNull" {
                code.op(WasmOpcode.f64ConvertI64S)
                code.op(WasmOpcode.i64ReinterpretF64)
                emitHelperCall(&code, ctx: ctx, "__kk_wasm_box_double", 1)
            }
            code.elseBranch()
            code.i64Const(L.nullSentinel)
            code.end()
        case "kk_char_compareTo":
            // The callable-reference/Comparable ABI must also work when
            // the statically typed inline path is inapplicable. Wasm Char
            // boxing is identity: compare unsigned UTF-16 code units and
            // return the normalized Native ABI sign, not their difference.
            extraLocals = 0
            func emitCodeUnit(_ local: Int) {
                code.localGet(local)
                code.i64Const(0xFFFF)
                code.op(WasmOpcode.i64And)
            }
            emitCodeUnit(0)
            emitCodeUnit(1)
            code.op(WasmOpcode.i64LtU)
            code.openIf(result: .i64)
            code.i64Const(-1)
            code.elseBranch()
            emitCodeUnit(0)
            emitCodeUnit(1)
            code.op(WasmOpcode.i64GtU)
            code.i64ExtendFromComparison()
            code.end()
        case "__kk_char_unicode_category", "__kk_char_is_uppercase", "__kk_char_is_lowercase":
            extraLocals = 0
            emitUnicodeCharPropertyBody(&code, ctx: ctx, name: name)
        case "__kk_char_uppercase_code":
            extraLocals = 5
            emitCharSimpleCaseBody(&code, ctx: ctx, kind: .upper)
        case "__kk_char_lowercase_code":
            extraLocals = 5
            emitCharSimpleCaseBody(&code, ctx: ctx, kind: .lower)
        case "__kk_char_titlecase_code":
            extraLocals = 5
            emitCharSimpleCaseBody(&code, ctx: ctx, kind: .title)
        case "__kk_wasm_char_upper", "__kk_wasm_char_lower", "__kk_wasm_char_title":
            extraLocals = 1
            emitCharSimpleCaseAliasBody(
                &code, ctx: ctx, argumentCount: argumentCount,
                kind: name == "__kk_wasm_char_title" ? .title
                    : name == "__kk_wasm_char_upper" ? .upper : .lower
            )
        case "__kk_wasm_char_upper_str", "__kk_char_uppercase_string", "__kk_char_titlecase_string":
            extraLocals = 5
            emitCharToStringCaseBody(&code, ctx: ctx, argumentCount: argumentCount, upper: true)
        case "__kk_wasm_char_lower_str", "__kk_char_lowercase_string":
            extraLocals = 5
            emitCharToStringCaseBody(&code, ctx: ctx, argumentCount: argumentCount, upper: false)
        case "__kk_wasm_string_is_empty", "__kk_wasm_string_is_not_empty":
            extraLocals = 3
            emitStringIsEmptyOrBlankBody(&code, ctx: ctx, blank: false,
                                         negate: name.hasSuffix("not_empty"),
                                         argumentCount: argumentCount)
        case "__kk_wasm_string_is_blank", "__kk_wasm_string_is_not_blank":
            extraLocals = 5
            emitStringIsEmptyOrBlankBody(&code, ctx: ctx, blank: true,
                                         negate: name.hasSuffix("not_blank"),
                                         argumentCount: argumentCount)
        case "__kk_wasm_string_reversed":
            extraLocals = 10
            emitStringReversedBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_compare_values",
             "compareNullable", "compareValues", "compareValuesUnchecked",
             "__kk_comparable_compareTo", "kk_comparable_compareTo",
             "kk_compare_any":
            extraLocals = 9
            emitCompareValuesBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_invoke_comparator", "__kk_compare_with_comparator":
            extraLocals = 1
            emitInvokeComparatorBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_natural_order", "naturalOrder":
            extraLocals = 1
            emitComparatorFactoryBody(&code, ctx: ctx, descending: false,
                                      argumentCount: argumentCount)
        case "__kk_wasm_reverse_order", "reverseOrder":
            extraLocals = 1
            emitComparatorFactoryBody(&code, ctx: ctx, descending: true,
                                      argumentCount: argumentCount)
        case "__kk_wasm_comparator_natural":
            extraLocals = 0
            code.localGet(1)
            code.localGet(2)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_compare_values", 2)
        case "__kk_wasm_comparator_desc":
            extraLocals = 0
            code.localGet(2)
            code.localGet(1)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_compare_values", 2)
        case "__kk_wasm_iterable_sum_int32":
            extraLocals = 0
            code.localGet(0)
            emitHelperCall(&code, ctx: ctx, "__kk_wasm_iterable_sum_int", 1)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i64ExtendI32S)
        case "__kk_wasm_stable_sort_with", "stableSortWith":
            extraLocals = 9
            emitStableSortBody(&code, ctx: ctx, mode: .comparator,
                               argumentCount: argumentCount)
        case "__kk_wasm_stable_sort_by_selector", "stableSortBySelector":
            extraLocals = 9
            emitStableSortBody(&code, ctx: ctx, mode: .selector,
                               argumentCount: argumentCount)
        case "__kk_wasm_stable_sort_by_comparison", "stableSortByComparison":
            extraLocals = 9
            emitStableSortBody(&code, ctx: ctx, mode: .comparison,
                               argumentCount: argumentCount)
        case "__kk_wasm_int_array_min_or_null", "__kk_wasm_int_array_max_or_null":
            extraLocals = 4
            emitSignedArrayExtremumOrNullBody(
                &code, ctx: ctx, maximum: name == "__kk_wasm_int_array_max_or_null",
                wide: false, argumentCount: argumentCount
            )
        case "__kk_wasm_long_array_min_or_null", "__kk_wasm_long_array_max_or_null":
            extraLocals = 4
            emitSignedArrayExtremumOrNullBody(
                &code, ctx: ctx, maximum: name == "__kk_wasm_long_array_max_or_null",
                wide: true, argumentCount: argumentCount
            )
        case "__kk_wasm_prim_array_sort", "stableSortImpl":
            extraLocals = 5
            emitPrimArraySortBody(&code, argumentCount: argumentCount)
        default:
            isHandled = false
            return nil
        }
        return finish(code: &code, extraLocals: extraLocals)
    }

    private static func emittedAggregateAndRenderingBody(
        _ name: String,
        _ code: inout WasmCode,
        argumentCount: Int,
        context ctx: WasmModuleContext,
        failureReason: inout WasmStubReason,
        isHandled: inout Bool
    ) -> WasmFunctionBody? {
        let extraLocals: Int
        switch name {
        case "kk_min_float", "kk_max_float", "kk_min_double", "kk_max_double":
            extraLocals = 0
            emitPrimitiveFloatingExtremumBody(
                &code,
                isFloat: name == "kk_min_float" || name == "kk_max_float",
                maximum: name == "kk_max_float" || name == "kk_max_double"
            )
        case "__kk_wasm_min_of", "minOf":
            extraLocals = 1
            emitMinMaxOfBody(&code, ctx: ctx, maximum: false,
                             argumentCount: argumentCount)
        case "__kk_wasm_max_of", "maxOf":
            extraLocals = 1
            emitMinMaxOfBody(&code, ctx: ctx, maximum: true,
                             argumentCount: argumentCount)
        case "__kk_wasm_iterable_sum_float":
            extraLocals = 4
            emitIterScalarBody(&code, ctx: ctx, mode: .sumFloat,
                               argumentCount: argumentCount)
        case "__kk_wasm_indexed_value_new":
            extraLocals = 1
            emitIndexedValueNewBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_prim_array_sum_int":
            extraLocals = 4
            emitPrimArrayScanBody(&code, ctx: ctx, mode: .sumInt,
                                  argumentCount: argumentCount, narrowIntResult: true)
        case "__kk_wasm_prim_array_sum_fp":
            extraLocals = 4
            emitPrimArrayScanBody(&code, ctx: ctx, mode: .sumFp,
                                  argumentCount: argumentCount)
        case "__kk_wasm_prim_array_sum_float":
            extraLocals = 4
            emitPrimArrayScanBody(&code, ctx: ctx, mode: .sumFloat,
                                  argumentCount: argumentCount)
        case "__kk_wasm_int_array_sorted":
            extraLocals = 5
            emitPrimArrayScanBody(&code, ctx: ctx, mode: .sortedCopy,
                                  argumentCount: argumentCount)
        case "__kk_wasm_int_array_sorted_desc":
            extraLocals = 5
            emitPrimArrayScanBody(&code, ctx: ctx, mode: .sortedCopyDesc,
                                  argumentCount: argumentCount)
        case "__kk_wasm_prim_array_sum_long":
            extraLocals = 4
            emitPrimArrayScanBody(&code, ctx: ctx, mode: .sumInt,
                                  argumentCount: argumentCount)
        case "__kk_println_any", "__kk_print_any", "__kk_wasm_println_int", "__kk_wasm_print_int":
            guard ctx.isWASI else {
                failureReason = .targetUnavailable
                return nil
            }
            ctx.module.addDataSegment(offset: L.newlineAddress, bytes: [0x0A])
            extraLocals = 1
            emitPrintAnyBody(
                &code, ctx: ctx,
                newline: name == "__kk_println_any" || name == "__kk_wasm_println_int",
                stringificationTag: name.hasSuffix("_int") ? 14 : 1
            )
        case "__kk_debugging_is_thread_state_runnable":
            // A running Wasm invocation is runnable; Native's bridge also
            // returns true. This is not a host thread/GC suspension query.
            extraLocals = 0
            code.i64Const(1)
        case "__kk_debugging_force_checked_shutdown_get":
            extraLocals = 0
            code.globalGet(ctx.forceCheckedShutdownGlobal)
        case "__kk_debugging_force_checked_shutdown_set":
            extraLocals = 0
            code.localGet(0)
            code.i64Const(0)
            code.op(WasmOpcode.i64Ne)
            code.i64ExtendFromComparison()
            code.globalSet(ctx.forceCheckedShutdownGlobal)
            code.i64Const(0)
        case "__kk_wasm_noop":
            extraLocals = 0
            code.i64Const(0)
        case "__kk_wasm_println_empty":
            guard ctx.isWASI else {
                failureReason = .targetUnavailable
                return nil
            }
            ctx.module.addDataSegment(offset: L.newlineAddress, bytes: [0x0A])
            extraLocals = 0
            emitPrintlnEmptyBody(&code, ctx: ctx)
        case "kk_list_to_string", "__kk_wasm_list_to_string":
            extraLocals = 6
            emitCollectionToStringBody(&code, ctx: ctx, mode: .list,
                                       argumentCount: argumentCount)
        case "__kk_wasm_map_to_string":
            extraLocals = 8
            emitCollectionToStringBody(&code, ctx: ctx, mode: .map,
                                       argumentCount: argumentCount)
        case "__kk_wasm_pair_to_string":
            extraLocals = 1
            emitPairToStringBody(&code, ctx: ctx)
        case "__kk_wasm_entry_to_string":
            extraLocals = 1
            emitEntryToStringBody(&code, ctx: ctx)
        case "__kk_wasm_triple_to_string":
            guard argumentCount == 1 else {
                failureReason = .invalidArity
                return nil
            }
            extraLocals = 0
            emitTripleToStringBody(&code, ctx: ctx)
        case "__kk_wasm_range_to_string":
            extraLocals = 3
            emitRangeToStringBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_indexed_value_to_string":
            extraLocals = 1
            emitIndexedValueToStringBody(&code, ctx: ctx)
        case "__kk_wasm_char_to_string":
            extraLocals = 2
            emitCharToStringBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_array_identity_to_string":
            extraLocals = 7
            emitArrayIdentityToStringBody(&code, ctx: ctx)
        case "__kk_system_exitProcess":
            let body = emittedSystemExitProcessBody(argumentCount: argumentCount, context: ctx)
            if body == nil {
                failureReason = argumentCount != 1 ? .invalidArity : .targetUnavailable
            }
            return body
        case "__kk_math_sqrt":
            extraLocals = 0
            code.localGet(0)
            code.op(WasmOpcode.f64ReinterpretI64)
            code.op(WasmOpcode.f64Sqrt)
            code.op(WasmOpcode.i64ReinterpretF64)
        case "__kk_wasm_string_to_int", "__kk_string_toInt_flat":
            extraLocals = 6
            emitStringParseIntBody(&code, ctx: ctx, wide: false, orNull: false,
                                   argumentCount: argumentCount)
        case "__kk_wasm_string_to_long", "__kk_string_toLong_flat":
            extraLocals = 6
            emitStringParseIntBody(&code, ctx: ctx, wide: true, orNull: false,
                                   argumentCount: argumentCount)
        case "__kk_string_toIntOrNull", "__kk_wasm_string_to_int_or_null", "__kk_string_toIntOrNull_flat":
            extraLocals = 6
            if argumentCount == 1 {
                emitStringParseNullableSignedBody(&code, ctx: ctx)
            } else if argumentCount == 2, name == "__kk_wasm_string_to_int_or_null" {
                emitStringParseNullableSignedBody(&code, ctx: ctx, argumentCount: argumentCount)
            } else {
                guard name != "__kk_string_toIntOrNull" else {
                    failureReason = .invalidArity
                    return nil
                }
                emitStringParseIntBody(&code, ctx: ctx, wide: false, orNull: true,
                                       argumentCount: argumentCount)
            }
        case "__kk_wasm_string_to_long_or_null",
             "__kk_string_toLongOrNull_flat":
            if argumentCount == 2, name == "__kk_wasm_string_to_long_or_null" {
                extraLocals = 7
                emitStringParseNullableSignedBody(&code, ctx: ctx, argumentCount: argumentCount, wide: true)
            } else {
                extraLocals = 6
                emitStringParseIntBody(&code, ctx: ctx, wide: true, orNull: true,
                                       argumentCount: argumentCount)
            }
        case "__kk_wasm_string_to_boolean":
            extraLocals = 2
            emitStringToBooleanBody(&code, argumentCount: argumentCount)
        case "__kk_wasm_string_to_double", "__kk_string_toDouble",
             "__kk_string_toDouble_flat":
            extraLocals = 6
            emitStringParseFpBody(&code, ctx: ctx, wide: true, orNull: false,
                                  argumentCount: argumentCount)
        case "__kk_wasm_string_to_float", "__kk_string_toFloat",
             "__kk_string_toFloat_flat":
            extraLocals = 6
            emitStringParseFpBody(&code, ctx: ctx, wide: false, orNull: false,
                                  argumentCount: argumentCount)
        case "__kk_wasm_string_to_double_or_null",
             "__kk_string_toDoubleOrNull", "__kk_string_toDoubleOrNull_flat":
            extraLocals = 6
            emitStringParseFpBody(&code, ctx: ctx, wide: true, orNull: true,
                                  argumentCount: argumentCount)
        case "__kk_wasm_string_to_float_or_null",
             "__kk_string_toFloatOrNull", "__kk_string_toFloatOrNull_flat":
            extraLocals = 6
            emitStringParseFpBody(&code, ctx: ctx, wide: false, orNull: true,
                                  argumentCount: argumentCount)
        case "__kk_wasm_string_substring_after",
             "__kk_wasm_string_substring_before",
             "__kk_wasm_string_substring_after_last",
             "__kk_wasm_string_substring_before_last",
             "__kk_wasm_string_substring_after_char",
             "__kk_wasm_string_substring_before_char",
             "__kk_wasm_string_substring_after_last_char",
             "__kk_wasm_string_substring_before_last_char":
            extraLocals = 6
            emitStringSliceAtMatchBody(&code, ctx: ctx, name: name,
                                       argumentCount: argumentCount)
        case "__kk_wasm_string_remove_prefix", "__kk_wasm_string_remove_suffix":
            extraLocals = 4
            emitStringRemoveAffixBody(&code, ctx: ctx,
                                      prefix: name.hasSuffix("prefix"),
                                      argumentCount: argumentCount)
        case "__kk_wasm_string_pad_start", "__kk_wasm_string_pad_end":
            extraLocals = 10
            emitStringPadBody(&code, ctx: ctx,
                              start: name.hasSuffix("pad_start"),
                              argumentCount: argumentCount)
        case "__kk_wasm_string_lines":
            extraLocals = 9
            emitStringLinesBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_wasm_join_to_string_full":
            extraLocals = 10
            emitJoinToStringFullBody(&code, ctx: ctx, argumentCount: argumentCount)
        case "__kk_assertions_enabled":
            extraLocals = 0
            code.globalGet(ctx.assertionsEnabledGlobal)
        case "kk_assertions_set_enabled":
            extraLocals = 0
            code.localGet(0)
            code.i64Const(0)
            code.op(WasmOpcode.i64Ne)
            code.i64ExtendFromComparison()
            code.globalSet(ctx.assertionsEnabledGlobal)
            code.i64Const(0)
        case "__kk_wasm_error", "__kk_wasm_todo":
            extraLocals = 0
            emitErrorTodoBody(&code, ctx: ctx, todo: name == "__kk_wasm_todo",
                              argumentCount: argumentCount)
        default:
            isHandled = false
            return nil
        }
        return finish(code: &code, extraLocals: extraLocals)
    }

    /// Floor division/remainder over signed runtime words. Int results are
    /// narrowed by KIR as on Native; Long retains all 64 bits.
    private static func emitSignedFloorDivMod(
        _ code: inout WasmCode, ctx: WasmModuleContext, remainder: Bool
    ) {
        let lhs = 0, rhs = 1, rawRemainder = 2
        code.localGet(rhs)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "/ by zero")
        emitThrow(&code, ctx: ctx, ctorName: "__kk_arithmetic_exception_new_message")
        code.end()

        // rem_s handles MIN/-1 (returns zero), but div_s traps.
        if !remainder {
            code.localGet(lhs)
            code.i64Const(.min)
            code.op(WasmOpcode.i64Eq)
            code.localGet(rhs)
            code.i64Const(-1)
            code.op(WasmOpcode.i64Eq)
            code.op(WasmOpcode.i32And)
            code.openIf()
            code.localGet(lhs)
            code.op(WasmOpcode.return)
            code.end()
        }

        code.localGet(lhs)
        code.localGet(rhs)
        code.op(WasmOpcode.i64RemS)
        code.localSet(rawRemainder)

        if remainder {
            code.localGet(rawRemainder)
        } else {
            code.localGet(lhs)
            code.localGet(rhs)
            code.op(WasmOpcode.i64DivS)
        }
        code.localGet(lhs)
        code.localGet(rhs)
        code.op(WasmOpcode.i64Xor)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.localGet(rawRemainder)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        code.op(WasmOpcode.i32And)
        code.openIf(result: .i64)
        if remainder {
            code.localGet(rhs)
        } else {
            code.i64Const(-1)
        }
        code.elseBranch()
        code.i64Const(0)
        code.end()
        code.op(WasmOpcode.i64Add)
    }

    static func emittedSystemExitProcessBody(
        argumentCount: Int, context ctx: WasmModuleContext
    ) -> WasmFunctionBody? {
        guard ctx.isWASI, argumentCount == 1 else { return nil }
        var code = WasmCode()
        code.localGet(0)
        code.op(WasmOpcode.i32WrapI64)
        code.call(ctx.wasmImportProcExit())
        // Kotlin exitProcess returns Nothing. A non-conforming host that
        // returns from proc_exit must not resume the Kotlin caller.
        code.op(WasmOpcode.unreachable)
        return finish(code: &code, extraLocals: 0)
    }

    static func finish(code: inout WasmCode, extraLocals: Int) -> WasmFunctionBody {
        var body = WasmCode()
        if extraLocals > 0 {
            body.u(1)
            body.u(UInt64(extraLocals))
            body.op(WasmValType.i64.rawValue)
        } else {
            body.u(0)
        }
        body.append(code)
        body.op(WasmOpcode.end)
        return WasmFunctionBody(bytes: body.bytes, directCallees: body.directCallees)
    }

    /// IEEE remainder selects the nearest integer quotient, with ties to even.
    /// Restoring division by powers of two avoids an overflowing x/y quotient.
    static func emitIEEEremainderBody(_ code: inout WasmCode, firstLocal: Int, nearest: Bool = true) {
        let r = firstLocal
        let d = firstLocal + 1
        let scaled = firstLocal + 2
        let odd = firstLocal + 3
        let infinity: Int64 = 0x7FF0_0000_0000_0000
        let two: Int64 = 0x4000_0000_0000_0000

        func value(_ code: inout WasmCode, _ local: Int) {
            code.localGet(local)
            code.op(WasmOpcode.f64ReinterpretI64)
        }
        func store(_ code: inout WasmCode, _ local: Int) {
            code.op(WasmOpcode.i64ReinterpretF64)
            code.localSet(local)
        }
        func subtract(_ code: inout WasmCode, _ divisor: Int) {
            value(&code, r)
            value(&code, divisor)
            code.op(WasmOpcode.f64Sub)
            store(&code, r)
        }
        for (argument, local) in [(0, r), (1, d)] {
            code.localGet(argument)
            code.i64Const(Int64.max)
            code.op(WasmOpcode.i64And)
            code.localSet(local)
        }

        // Invalid operands (NaN, infinite dividend or zero divisor) yield NaN.
        code.localGet(r)
        code.i64Const(infinity)
        code.op(WasmOpcode.i64GeU)
        code.localGet(d)
        code.i64Const(infinity)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.localGet(d)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32Or)
        code.returnIf(0x7FF8_0000_0000_0000)

        // An infinite divisor or either signed zero dividend returns x.
        code.localGet(d)
        code.i64Const(infinity)
        code.op(WasmOpcode.i64Eq)
        code.localGet(r)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.localGet(0)
        code.op(WasmOpcode.return)
        code.end()

        // Scale the divisor so that the integer part can be removed exactly
        // one binary digit at a time, without constructing the quotient.
        code.localGet(d)
        code.localSet(scaled)
        code.openBlock()
        code.openLoop()
        value(&code, scaled)
        value(&code, r)
        code.i64Const(two)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.op(WasmOpcode.f64Div)
        code.op(WasmOpcode.f64Gt)
        code.brIf(1)
        value(&code, scaled)
        code.i64Const(two)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.op(WasmOpcode.f64Mul)
        store(&code, scaled)
        code.br(0)
        code.end()
        code.end()

        code.openBlock()
        code.openLoop()
        code.localGet(scaled)
        code.localGet(d)
        code.op(WasmOpcode.i64Eq)
        code.brIf(1)
        code.localGet(r)
        code.localGet(scaled)
        code.op(WasmOpcode.i64GeU)
        code.openIf()
        subtract(&code, scaled)
        code.end()
        value(&code, scaled)
        code.i64Const(two)
        code.op(WasmOpcode.f64ReinterpretI64)
        code.op(WasmOpcode.f64Div)
        store(&code, scaled)
        code.br(0)
        code.end()
        code.end()

        // Final binary digit; only nearest-even needs the quotient parity.
        code.localGet(r)
        code.localGet(d)
        code.op(WasmOpcode.i64GeU)
        code.openIf()
        subtract(&code, d)
        if nearest {
            code.i64Const(1)
            code.localSet(odd)
        }
        code.end()

        if nearest {
            // Compare r with d-r rather than d/2, which can underflow.
            value(&code, r)
            value(&code, d)
            value(&code, r)
            code.op(WasmOpcode.f64Sub)
            code.op(WasmOpcode.f64Gt)
            value(&code, r)
            value(&code, d)
            value(&code, r)
            code.op(WasmOpcode.f64Sub)
            code.op(WasmOpcode.f64Eq)
            code.localGet(odd)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.i32And)
            code.op(WasmOpcode.i32Or)
            code.openIf()
            subtract(&code, d)
            code.end()
        }

        // Restore the dividend sign (also on a zero remainder).
        code.localGet(r)
        code.localGet(0)
        code.i64Const(Int64.min)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Xor)
    }

    static func emitHelperCall(
        _ code: inout WasmCode,
        ctx: WasmModuleContext,
        _ name: String,
        _ argumentCount: Int
    ) {
        code.call(ctx.emittedHelperIndex(for: name, argumentCount: argumentCount))
    }

    /// Kotlin rounds half ties toward positive infinity and saturates at
    /// the signed destination width. Unlike trunc_sat, NaN must throw.
    private static func emitRoundToInteger(
        _ code: inout WasmCode, ctx: WasmModuleContext, isFloat: Bool, wide: Bool
    ) {
        let value = 1, floor = 2
        code.localGet(0)
        if isFloat {
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.f32ReinterpretI32)
            code.op(WasmOpcode.f64PromoteF32)
            code.op(WasmOpcode.i64ReinterpretF64)
        }
        code.localSet(value)

        func load(_ local: Int, into code: inout WasmCode) {
            code.localGet(local)
            code.op(WasmOpcode.f64ReinterpretI64)
        }
        load(value, into: &code)
        load(value, into: &code)
        code.op(WasmOpcode.f64Ne)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "Cannot round NaN value.")
        emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
        code.end()

        // Do not floor(value + 0.5): the addition can round a representable
        // value just below a half up to the tie before flooring.
        load(value, into: &code)
        code.op(WasmOpcode.f64Floor)
        code.op(WasmOpcode.i64ReinterpretF64)
        code.localSet(floor)
        load(floor, into: &code)
        load(value, into: &code)
        load(floor, into: &code)
        code.op(WasmOpcode.f64Sub)
        code.i64Const(Int64(bitPattern: Double(0.5).bitPattern))
        code.op(WasmOpcode.f64ReinterpretI64)
        code.op(WasmOpcode.f64Ge)
        code.op(WasmOpcode.f64ConvertI32S)
        code.op(WasmOpcode.f64Add)
        // For infinity the delta comparison is false; the infinite floor
        // reaches the saturating conversion unchanged.
        code.truncSat(wide ? WasmOpcode.i64TruncSatF64S : WasmOpcode.i32TruncSatF64S)
        if !wide {
            code.op(WasmOpcode.i64ExtendI32S)
        }
    }

    static func emitLoadAt(
        _ code: inout WasmCode,
        baseLocal: Int,
        byteOffset: Int64
    ) {
        code.localGet(baseLocal)
        code.op(WasmOpcode.i32WrapI64)
        if byteOffset < 0 {
            code.i32Const(Int32(byteOffset))
            code.op(WasmOpcode.i32Add)
            code.i64Load(offset: 0)
        } else {
            code.i64Load(offset: UInt64(byteOffset))
        }
    }

    private static let wasiFileTransferChunkSize: Int64 = 8_192

    // Buffer tails are one segment. WASI iovec and byte count both require
    // four-byte alignment; the packed ByteArray payload follows them.
    private static func wasiFileTransferScratch(ctx: WasmModuleContext) -> (Int32, Int32, Int32) {
        let storage = ctx.dataOffset(for: Array(repeating: 0, count: Int(wasiFileTransferChunkSize) + 15))
        let iovec = Int32(truncatingIfNeeded: (storage + 3) & ~3)
        let count = iovec &+ 8
        return (iovec, count, count &+ 4)
    }

    private static func emitWASIFileTransferValidation(
        _ code: inout WasmCode, ctx: WasmModuleContext, isWrite: Bool
    ) {
        let descriptor = 0, array = 1, offset = 2, byteCount = 3
        let requested = 4, index = 7
        let ioException = "$__kk_wasm_io_exception_new_message"
        let operation = isWrite ? "Write" : "Read"
        let rangeName = isWrite ? "Source" : "Destination"

        code.localGet(descriptor)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "Stream Closed")
        emitThrow(&code, ctx: ctx, ctorName: ioException)
        code.end()
        // The source descriptor is a signed Kotlin Int, not an arbitrary
        // i64 whose low 32 bits could name a different guest descriptor.
        code.localGet(descriptor)
        code.i64Const(Int64(Int32.max))
        code.op(WasmOpcode.i64GtU)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "\(operation) failed: Bad file descriptor")
        emitThrow(&code, ctx: ctx, ctorName: ioException)
        code.end()
        code.localGet(byteCount)
        code.i64Const(0)
        code.op(WasmOpcode.i64LtS)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "byteCount (")
        code.localGet(byteCount)
        code.i64Const(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitLiteralString(&code, ctx: ctx, ") < 0")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
        code.end()
        code.localGet(byteCount)
        code.op(WasmOpcode.i64Eqz)
        code.returnIf(0)

        // Check heap address, header and full backing extent before narrowing
        // addresses or touching host I/O. The allocation end is inclusive for
        // a zero-sized array, which still cannot satisfy a positive read.
        code.op(WasmOpcode.memorySize)
        code.u(0)
        code.i64ExtendFromComparison()
        code.i64Const(16)
        code.op(WasmOpcode.i64Shl)
        code.localTee(requested)
        code.globalGet(ctx.heapGlobal)
        code.op(WasmOpcode.i64GtU)
        code.openIf(result: .i64)
        code.globalGet(ctx.heapGlobal)
        code.elseBranch()
        code.localGet(requested)
        code.end()
        code.localSet(requested) // effective heap end until host length is known
        code.localGet(array)
        code.globalGet(ctx.dataEndGlobal)
        code.i64Const(16)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i64LtU)
        code.localGet(array)
        code.localGet(requested)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.localGet(array)
        code.i64Const(7)
        code.op(WasmOpcode.i64And)
        code.i64Truthy()
        code.op(WasmOpcode.i32Or)
        code.openIf(result: .i32)
        code.i32Const(1)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: array, byteOffset: L.typeIDOffset)
        code.localTee(index)
        code.i64Const(L.arrayTypeID)
        code.op(WasmOpcode.i64Ne)
        code.localGet(index)
        code.i64Const(stableNominalTypeID("kotlin.ByteArray"))
        code.op(WasmOpcode.i64Ne)
        code.op(WasmOpcode.i32And)
        code.openIf(result: .i32)
        code.i32Const(1)
        code.elseBranch()
        emitLoadAt(&code, baseLocal: array, byteOffset: L.metaOffset)
        code.localTee(index)
        code.localGet(requested)
        code.localGet(array)
        code.op(WasmOpcode.i64Sub)
        code.i64Const(3)
        code.op(WasmOpcode.i64ShrU)
        code.op(WasmOpcode.i64GtU)
        // Compare by subtraction so offset + byteCount cannot wrap.
        code.localGet(offset)
        code.localGet(index)
        code.op(WasmOpcode.i64GtU)
        code.op(WasmOpcode.i32Or)
        code.openIf(result: .i32)
        code.i32Const(1)
        code.elseBranch()
        code.localGet(byteCount)
        code.localGet(index)
        code.localGet(offset)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtU)
        code.end()
        code.end()
        code.end()
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "\(rangeName) range [")
        code.localGet(offset)
        code.i64Const(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitLiteralString(&code, ctx: ctx, ", ")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.localGet(offset)
        code.localGet(byteCount)
        code.op(WasmOpcode.i64Add)
        code.i64Const(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitLiteralString(&code, ctx: ctx, ") is out of bounds.")
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        emitThrow(&code, ctx: ctx, ctorName: "__kk_illegal_argument_exception_new_message")
        code.end()
    }

    private static func emitWASIFileTransferHostError(
        _ code: inout WasmCode, ctx: WasmModuleContext, errno: Int, isWrite: Bool
    ) {
        let ioException = "$__kk_wasm_io_exception_new_message"
        let operation = isWrite ? "Write" : "Read"
        code.localGet(errno)
        code.i64Truthy()
        code.openIf()
        code.localGet(errno)
        code.i64Const(8) // WASI errno::badf
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        emitLiteralString(&code, ctx: ctx, "\(operation) failed: Bad file descriptor")
        code.elseBranch()
        emitLiteralString(&code, ctx: ctx, "\(operation) failed: WASI errno ")
        code.localGet(errno)
        code.i64Const(1)
        emitHelperCall(&code, ctx: ctx, "kk_any_to_string", 2)
        emitHelperCall(&code, ctx: ctx, "__kk_string_concat_flat", 2)
        code.end()
        emitThrow(&code, ctx: ctx, ctorName: ioException)
        code.end()
    }

    private static func emitWASIFileReadBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, fdReadImport: Int
    ) {
        let descriptor = 0, destination = 1, offset = 2, byteCount = 3
        let requested = 4, errno = 5, bytesRead = 6, index = 7

        let ioException = "$__kk_wasm_io_exception_new_message"
        emitWASIFileTransferValidation(&code, ctx: ctx, isWrite: false)
        let (iovec, nread, buffer) = wasiFileTransferScratch(ctx: ctx)
        code.localGet(byteCount)
        code.i64Const(wasiFileTransferChunkSize)
        code.op(WasmOpcode.i64GtS)
        code.openIf(result: .i64)
        code.i64Const(wasiFileTransferChunkSize)
        code.elseBranch()
        code.localGet(byteCount)
        code.end()
        code.localSet(requested)
        code.i32Const(iovec)
        code.i32Const(buffer)
        code.i32Store(offset: 0, align: 2)
        code.i32Const(iovec)
        code.localGet(requested)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Store(offset: 4, align: 2)

        code.openLoop()
        code.i32Const(nread)
        code.i32Const(0)
        code.i32Store(offset: 0, align: 2)
        code.localGet(descriptor)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(iovec)
        code.i32Const(1)
        code.i32Const(nread)
        code.call(fdReadImport)
        code.op(WasmOpcode.i64ExtendI32U)
        code.localTee(errno)
        code.i64Const(27) // WASI errno::intr
        code.op(WasmOpcode.i64Eq)
        code.brIf(0)
        code.end()
        emitWASIFileTransferHostError(&code, ctx: ctx, errno: errno, isWrite: false)

        code.i32Const(nread)
        code.i32Load(offset: 0, align: 2)
        code.op(WasmOpcode.i64ExtendI32U)
        code.localTee(bytesRead)
        code.localGet(requested)
        code.op(WasmOpcode.i64GtU)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "Read failed: invalid WASI byte count")
        emitThrow(&code, ctx: ctx, ctorName: ioException)
        code.end()
        code.i64Const(0)
        code.localSet(index)
        code.beginCountedLoop(index: index, limit: bytesRead, unsigned: true)
        code.localGet(destination)
        code.localGet(offset)
        code.localGet(index)
        code.op(WasmOpcode.i64Add)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(buffer)
        code.localGet(index)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.i64Load8S()
        code.i64Store(offset: 0)
        code.endCountedLoop(index: index)
        code.localGet(bytesRead)
    }

    private static func emitWASIFileWriteBody(
        _ code: inout WasmCode, ctx: WasmModuleContext, fdWriteImport: Int
    ) {
        let descriptor = 0, source = 1, offset = 2, byteCount = 3
        let written = 4, chunk = 5, copied = 6, sent = 7, result = 8
        let ioException = "$__kk_wasm_io_exception_new_message"
        emitWASIFileTransferValidation(&code, ctx: ctx, isWrite: true)

        let (iovec, nwritten, buffer) = wasiFileTransferScratch(ctx: ctx)
        code.i64Const(0)
        code.localSet(written)
        code.beginCountedLoop(index: written, limit: byteCount, unsigned: true)
        code.localGet(byteCount)
        code.localGet(written)
        code.op(WasmOpcode.i64Sub)
        code.localTee(chunk)
        code.i64Const(wasiFileTransferChunkSize)
        code.op(WasmOpcode.i64GtU)
        code.openIf()
        code.i64Const(wasiFileTransferChunkSize)
        code.localSet(chunk)
        code.end()

        // Pack one chunk from the language's i64 ByteArray slots.
        code.i64Const(0)
        code.localSet(copied)
        code.beginCountedLoop(index: copied, limit: chunk, unsigned: true)
        code.i32Const(buffer)
        code.localGet(copied)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.localGet(source)
        code.localGet(offset)
        code.localGet(written)
        code.op(WasmOpcode.i64Add)
        code.localGet(copied)
        code.op(WasmOpcode.i64Add)
        code.i64Const(8)
        code.op(WasmOpcode.i64Mul)
        code.op(WasmOpcode.i64Add)
        code.op(WasmOpcode.i32WrapI64)
        code.i64Load(offset: 0)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Store8()
        code.endCountedLoop(index: copied)

        // A short successful write advances only within this packed chunk.
        // EINTR retries the same vector without duplicating written data.
        code.i64Const(0)
        code.localSet(sent)
        code.beginCountedLoop(index: sent, limit: chunk, unsigned: true)
        code.i32Const(iovec)
        code.i32Const(buffer)
        code.localGet(sent)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i32Add)
        code.i32Store(offset: 0, align: 2)
        code.i32Const(iovec)
        code.localGet(chunk)
        code.localGet(sent)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Store(offset: 4, align: 2)
        code.i32Const(nwritten)
        code.i32Const(0)
        code.i32Store(offset: 0, align: 2)
        code.localGet(descriptor)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(iovec)
        code.i32Const(1)
        code.i32Const(nwritten)
        code.call(fdWriteImport)
        code.op(WasmOpcode.i64ExtendI32U)
        code.localTee(result)
        code.i64Const(27) // WASI errno::intr
        code.op(WasmOpcode.i64Eq)
        code.brIf(0)
        emitWASIFileTransferHostError(&code, ctx: ctx, errno: result, isWrite: true)

        code.i32Const(nwritten)
        code.i32Load(offset: 0, align: 2)
        code.op(WasmOpcode.i64ExtendI32U)
        code.localTee(result)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "Write failed: Input/output error")
        emitThrow(&code, ctx: ctx, ctorName: ioException)
        code.end()
        code.localGet(result)
        code.localGet(chunk)
        code.localGet(sent)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64GtU)
        code.openIf()
        emitLiteralString(&code, ctx: ctx, "Write failed: invalid WASI byte count")
        emitThrow(&code, ctx: ctx, ctorName: ioException)
        code.end()
        code.localGet(sent)
        code.localGet(result)
        code.op(WasmOpcode.i64Add)
        code.localSet(sent)
        code.br(0)
        code.end()
        code.end()

        code.localGet(written)
        code.localGet(chunk)
        code.op(WasmOpcode.i64Add)
        code.localSet(written)
        code.br(0)
        code.end()
        code.end()
        code.i64Const(0) // Existing Kotlin bridge returns Unit.
    }

    static func emitAddress(
        _ code: inout WasmCode,
        baseLocal: Int,
        byteOffset: Int64
    ) {
        code.localGet(baseLocal)
        code.op(WasmOpcode.i32WrapI64)
        if byteOffset != 0 {
            code.i32Const(Int32(byteOffset))
            code.op(WasmOpcode.i32Add)
        }
    }

    static func emitStoreAt(
        _ code: inout WasmCode,
        baseLocal: Int,
        byteOffset: Int64,
        valueLocal: Int
    ) {
        emitAddress(&code, baseLocal: baseLocal, byteOffset: byteOffset)
        code.localGet(valueLocal)
        code.i64Store(offset: 0)
    }

    static func emitStoreAtConst(
        _ code: inout WasmCode,
        baseLocal: Int,
        byteOffset: Int64,
        value: Int64
    ) {
        emitAddress(&code, baseLocal: baseLocal, byteOffset: byteOffset)
        code.i64Const(value)
        code.i64Store(offset: 0)
    }
}

extension WasmRuntimeHelpers {
    /// Scale so the dominant square remains representable. A compensated
    /// sum of squares keeps near-rounding-boundary accuracy; a negligible
    /// smaller square may round to zero without losing result precision.
    static func emitHypotBody(_ code: inout WasmCode, firstLocal: Int) {
        let a = firstLocal
        let b = firstLocal + 1
        let backscale = firstLocal + 2
        let p = firstLocal + 3
        let q = firstLocal + 4
        let ep = firstLocal + 5
        let eq = firstLocal + 6
        let sum = firstLocal + 7
        let root = firstLocal + 8
        let rootSquare = firstLocal + 9
        let rootError = firstLocal + 10
        let hi = firstLocal + 11
        let lo = firstLocal + 12
        let infinity: Int64 = 0x7FF0_0000_0000_0000

        func powerOfTwo(_ exponent: Int) -> Int64 {
            Int64(1023 + exponent) << 52
        }
        func value(_ code: inout WasmCode, _ local: Int) {
            code.localGet(local)
            code.op(WasmOpcode.f64ReinterpretI64)
        }
        func constant(_ code: inout WasmCode, _ exponent: Int) {
            code.i64Const(powerOfTwo(exponent))
            code.op(WasmOpcode.f64ReinterpretI64)
        }
        func store(_ code: inout WasmCode, _ local: Int) {
            code.op(WasmOpcode.i64ReinterpretF64)
            code.localSet(local)
        }
        func scale(_ code: inout WasmCode, _ exponent: Int) {
            for local in [a, b] {
                value(&code, local)
                constant(&code, exponent)
                code.op(WasmOpcode.f64Mul)
                store(&code, local)
            }
            code.i64Const(powerOfTwo(-exponent))
            code.localSet(backscale)
        }
        // Split the significand into disjoint high and low parts. The
        // products of the parts recover the error in rounded x*x.
        func square(_ code: inout WasmCode, _ x: Int, _ result: Int, _ error: Int) {
            value(&code, x)
            value(&code, x)
            code.op(WasmOpcode.f64Mul)
            store(&code, result)
            code.localGet(x)
            code.i64Const(-0x0800_0000)
            code.op(WasmOpcode.i64And)
            code.localSet(hi)
            value(&code, x)
            value(&code, hi)
            code.op(WasmOpcode.f64Sub)
            store(&code, lo)
            value(&code, hi)
            value(&code, hi)
            code.op(WasmOpcode.f64Mul)
            value(&code, result)
            code.op(WasmOpcode.f64Sub)
            value(&code, hi)
            value(&code, lo)
            code.op(WasmOpcode.f64Mul)
            constant(&code, 1)
            code.op(WasmOpcode.f64Mul)
            code.op(WasmOpcode.f64Add)
            value(&code, lo)
            value(&code, lo)
            code.op(WasmOpcode.f64Mul)
            code.op(WasmOpcode.f64Add)
            store(&code, error)
        }
        for (argument, local) in [(0, a), (1, b)] {
            code.localGet(argument)
            code.i64Const(Int64.max)
            code.op(WasmOpcode.i64And)
            code.localSet(local)
        }
        // Infinity takes precedence over NaN.
        for local in [a, b] {
            code.localGet(local)
            code.i64Const(infinity)
            code.op(WasmOpcode.i64Eq)
        }
        code.op(WasmOpcode.i32Or)
        code.returnIf(infinity)
        for local in [a, b] {
            code.localGet(local)
            code.i64Const(infinity)
            code.op(WasmOpcode.i64GtU)
        }
        code.op(WasmOpcode.i32Or)
        code.returnIf(0x7FF8_0000_0000_0000)

        code.localGet(a)
        code.localGet(b)
        code.op(WasmOpcode.i64LtU)
        code.openIf()
        code.localGet(a)
        code.localSet(hi)
        code.localGet(b)
        code.localSet(a)
        code.localGet(hi)
        code.localSet(b)
        code.end()
        code.localGet(b)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.localGet(a)
        code.op(WasmOpcode.return)
        code.end()

        code.i64Const(powerOfTwo(0))
        code.localSet(backscale)
        code.localGet(a)
        code.i64Const(powerOfTwo(500))
        code.op(WasmOpcode.i64GeU)
        code.openIf()
        scale(&code, -600)
        code.elseBranch()
        code.localGet(a)
        code.i64Const(powerOfTwo(-500))
        code.op(WasmOpcode.i64LtU)
        code.openIf()
        scale(&code, 600)
        code.end()
        code.end()

        square(&code, a, p, ep)
        square(&code, b, q, eq)
        value(&code, p)
        value(&code, q)
        code.op(WasmOpcode.f64Add)
        store(&code, sum)
        value(&code, sum)
        code.op(WasmOpcode.f64Sqrt)
        store(&code, root)
        square(&code, root, rootSquare, rootError)

        // Apply one residual correction to the square root, including the
        // rounding errors of the two input squares, sum, and output square.
        value(&code, root)
        value(&code, sum)
        value(&code, rootSquare)
        code.op(WasmOpcode.f64Sub)
        value(&code, rootError)
        code.op(WasmOpcode.f64Sub)
        value(&code, q)
        value(&code, sum)
        value(&code, p)
        code.op(WasmOpcode.f64Sub)
        code.op(WasmOpcode.f64Sub)
        code.op(WasmOpcode.f64Add)
        value(&code, ep)
        code.op(WasmOpcode.f64Add)
        value(&code, eq)
        code.op(WasmOpcode.f64Add)
        value(&code, root)
        constant(&code, 1)
        code.op(WasmOpcode.f64Mul)
        code.op(WasmOpcode.f64Div)
        code.op(WasmOpcode.f64Add)
        value(&code, backscale)
        code.op(WasmOpcode.f64Mul)
        code.op(WasmOpcode.i64ReinterpretF64)
    }

    /// IEEE nextafter: compare values, then adjust the magnitude by one ULP.
    static func emitNextTowardsBody(_ code: inout WasmCode, isFloat: Bool) {
        let signBit: Int64 = isFloat ? 0x8000_0000 : Int64.min
        let magnitudeMask: Int64 = isFloat ? 0x7FFF_FFFF : Int64.max
        let infinity: Int64 = isFloat ? 0x7F80_0000 : 0x7FF0_0000_0000_0000
        let nan: Int64 = isFloat ? 0x7FC0_0000 : 0x7FF8_0000_0000_0000

        // NaN inputs produce NaN.
        for index in 0..<2 {
            code.localGet(index)
            code.i64Const(magnitudeMask)
            code.op(WasmOpcode.i64And)
            code.i64Const(infinity)
            code.op(WasmOpcode.i64GtU)
        }
        code.op(WasmOpcode.i32Or)
        code.returnIf(nan)

        func emitValue(_ code: inout WasmCode, local: Int) {
            code.localGet(local)
            if isFloat {
                code.op(WasmOpcode.i32WrapI64)
                code.op(WasmOpcode.f32ReinterpretI32)
            } else {
                code.op(WasmOpcode.f64ReinterpretI64)
            }
        }
        // Equal values include opposite signed zeros: return the target bits.
        emitValue(&code, local: 0)
        emitValue(&code, local: 1)
        code.op(isFloat ? WasmOpcode.f32Eq : WasmOpcode.f64Eq)
        code.openIf()
        code.localGet(1)
        if isFloat {
            code.i64Const(0xFFFF_FFFF)
            code.op(WasmOpcode.i64And)
        }
        code.op(WasmOpcode.return)
        code.end()

        // From either zero, take the least subnormal in the target direction.
        code.localGet(0)
        code.i64Const(magnitudeMask)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.localGet(1)
        code.i64Const(signBit)
        code.op(WasmOpcode.i64And)
        code.i64Const(1)
        code.op(WasmOpcode.i64Or)
        code.op(WasmOpcode.return)
        code.end()

        // The raw representation increases with positive numbers, decreases
        // with negative numbers. XOR "towards greater" with the sign bit.
        emitValue(&code, local: 0)
        emitValue(&code, local: 1)
        code.op(isFloat ? WasmOpcode.f32Lt : WasmOpcode.f64Lt)
        code.localGet(0)
        code.i64Const(signBit)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32Eq)
        code.openIf(result: .i64)
        code.localGet(0)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.elseBranch()
        code.localGet(0)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.end()
        if isFloat {
            code.i64Const(0xFFFF_FFFF)
            code.op(WasmOpcode.i64And)
        }
    }

    /// Math.scalb uses one correctly rounded power-of-two scaling. Normalize
    /// finite significands, adjust the exponent in i64, then round once when
    /// the result is subnormal. No host floating-point or memory dependency.
    static func emitScalbBody(_ code: inout WasmCode, localBase: Int, fractionBits: Int) {
        let isFloat = fractionBits == 23
        let largestExponent: Int64 = isFloat ? 255 : 2047
        let signBit: Int64 = isFloat ? 0x8000_0000 : Int64.min
        let implicitBit = Int64(1) << fractionBits
        let fractionMask = implicitBit - 1
        let sign = localBase
        let exponent = localBase + 1
        let significand = localBase + 2
        let shift = localBase + 3
        let quotient = localBase + 4
        let half = localBase + 5
        let remainder = localBase + 6

        code.localGet(0)
        code.i64Const(signBit)
        code.op(WasmOpcode.i64And)
        code.localSet(sign)
        code.localGet(0)
        code.i64Const(Int64(fractionBits))
        code.op(WasmOpcode.i64ShrU)
        code.i64Const(largestExponent)
        code.op(WasmOpcode.i64And)
        code.localSet(exponent)
        code.localGet(0)
        code.i64Const(fractionMask)
        code.op(WasmOpcode.i64And)
        code.localSet(significand)

        // Preserve signed zeros, infinities and NaNs.
        code.localGet(exponent)
        code.i64Const(largestExponent)
        code.op(WasmOpcode.i64Eq)
        code.localGet(exponent)
        code.op(WasmOpcode.i64Eqz)
        code.localGet(significand)
        code.op(WasmOpcode.i64Eqz)
        code.op(WasmOpcode.i32And)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        code.localGet(0)
        if isFloat {
            code.i64Const(0xFFFF_FFFF)
            code.op(WasmOpcode.i64And)
        }
        code.op(WasmOpcode.return)
        code.end()

        // Normalize a nonzero subnormal (at most fractionBits shifts).
        code.localGet(exponent)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(1)
        code.localSet(exponent)
        code.openBlock()
        code.openLoop()
        code.localGet(significand)
        code.i64Const(implicitBit)
        code.op(WasmOpcode.i64GeU)
        code.brIf(1)
        code.localGet(significand)
        code.i64Const(1)
        code.op(WasmOpcode.i64Shl)
        code.localSet(significand)
        code.localGet(exponent)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.localSet(exponent)
        code.br(0)
        code.end()
        code.end()
        code.elseBranch()
        code.localGet(significand)
        code.i64Const(implicitBit)
        code.op(WasmOpcode.i64Or)
        code.localSet(significand)
        code.end()

        code.localGet(exponent)
        code.localGet(1)
        code.op(WasmOpcode.i32WrapI64)
        code.op(WasmOpcode.i64ExtendI32S)
        code.op(WasmOpcode.i64Add)
        code.localSet(exponent)

        code.localGet(exponent)
        code.i64Const(largestExponent)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        code.localGet(sign)
        code.i64Const(largestExponent << fractionBits)
        code.op(WasmOpcode.i64Or)
        code.op(WasmOpcode.return)
        code.end()

        // A normal result is exact. A rounded subnormal can become the
        // least normal encoding, so keep the carry from the rounded fraction.
        code.localGet(exponent)
        code.i64Const(1)
        code.op(WasmOpcode.i64GeS)
        code.openIf()
        code.localGet(sign)
        code.localGet(exponent)
        code.i64Const(Int64(fractionBits))
        code.op(WasmOpcode.i64Shl)
        code.op(WasmOpcode.i64Or)
        code.localGet(significand)
        code.i64Const(fractionMask)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Or)
        code.op(WasmOpcode.return)
        code.end()

        code.i64Const(1)
        code.localGet(exponent)
        code.op(WasmOpcode.i64Sub)
        code.localTee(shift)
        code.i64Const(Int64(fractionBits + 1))
        code.op(WasmOpcode.i64GtU)
        code.openIf()
        code.localGet(sign)
        code.op(WasmOpcode.return)
        code.end()

        code.localGet(significand)
        code.localGet(shift)
        code.op(WasmOpcode.i64ShrU)
        code.localSet(quotient)
        code.localGet(significand)
        code.localGet(quotient)
        code.localGet(shift)
        code.op(WasmOpcode.i64Shl)
        code.op(WasmOpcode.i64Sub)
        code.localSet(remainder)
        code.i64Const(1)
        code.localGet(shift)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64Shl)
        code.localSet(half)
        // Round nearest, ties to even, using exact discarded integer bits.
        code.localGet(remainder)
        code.localGet(half)
        code.op(WasmOpcode.i64GtU)
        code.localGet(remainder)
        code.localGet(half)
        code.op(WasmOpcode.i64Eq)
        code.localGet(quotient)
        code.i64Const(1)
        code.op(WasmOpcode.i64And)
        code.i64Const(1)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32And)
        code.op(WasmOpcode.i32Or)
        code.op(WasmOpcode.i64ExtendI32U)
        code.localGet(quotient)
        code.op(WasmOpcode.i64Add)
        code.localGet(sign)
        code.op(WasmOpcode.i64Or)
    }

    /// Float FMA needs a single rounding; merely promoting, multiplying,
    /// adding in f64 and demoting can double-round a midpoint incorrectly.
    /// A finite f32 product is exact in f64 (at most 48 significand bits).
    /// All its possible sums with a finite f32 addend and residuals fit the
    /// normal f64 range, so use error-free TwoSum for the addition. Rounding
    /// that exact sum to odd in f64 before demotion avoids double rounding.
    /// See Boldo and Melquiond, "Emulation of FMA and correctly-rounded sums:
    /// proved algorithms using rounding to odd", IEEE TC 57(4), 2008.
    static func emitFloatFmaBody(_ code: inout WasmCode, localBase: Int) {
        let product = localBase
        let addend = localBase + 1
        let sum = localBase + 2
        let z = localBase + 3
        let residual = localBase + 4

        func promote(_ code: inout WasmCode, _ local: Int) {
            code.localGet(local)
            code.op(WasmOpcode.i32WrapI64)
            code.op(WasmOpcode.f32ReinterpretI32)
            code.op(WasmOpcode.f64PromoteF32)
        }
        func loadDouble(_ code: inout WasmCode, _ local: Int) {
            code.localGet(local)
            code.op(WasmOpcode.f64ReinterpretI64)
        }
        func storeDouble(_ code: inout WasmCode, _ local: Int) {
            code.op(WasmOpcode.i64ReinterpretF64)
            code.localSet(local)
        }
        func demote(_ code: inout WasmCode) {
            code.op(WasmOpcode.f32DemoteF64)
            code.op(WasmOpcode.i32ReinterpretF32)
            code.op(WasmOpcode.i64ExtendI32U)
        }

        promote(&code, 0)
        promote(&code, 1)
        code.op(WasmOpcode.f64Mul)
        storeDouble(&code, product)
        promote(&code, 2)
        storeDouble(&code, addend)
        loadDouble(&code, product)
        loadDouble(&code, addend)
        code.op(WasmOpcode.f64Add)
        storeDouble(&code, sum)

        // Non-finite arithmetic already gives the specified NaN/infinity.
        // An odd finite rounded sum is already the round-to-odd value,
        // whether exact or inexact; neither path requires a residual.
        code.localGet(sum)
        code.i64Const(Int64.max)
        code.op(WasmOpcode.i64And)
        code.i64Const(0x7FF0_0000_0000_0000)
        code.op(WasmOpcode.i64GeU)
        code.localGet(sum)
        code.i64Const(1)
        code.op(WasmOpcode.i64And)
        code.i64Const(1)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf()
        loadDouble(&code, sum)
        demote(&code)
        code.op(WasmOpcode.return)
        code.end()

        // TwoSum: z = sum - product;
        // residual = (product - (sum - z)) + (addend - z).
        loadDouble(&code, sum)
        loadDouble(&code, product)
        code.op(WasmOpcode.f64Sub)
        storeDouble(&code, z)
        loadDouble(&code, product)
        loadDouble(&code, sum)
        loadDouble(&code, z)
        code.op(WasmOpcode.f64Sub)
        code.op(WasmOpcode.f64Sub)
        loadDouble(&code, addend)
        loadDouble(&code, z)
        code.op(WasmOpcode.f64Sub)
        code.op(WasmOpcode.f64Add)
        storeDouble(&code, residual)

        code.localGet(residual)
        code.i64Const(Int64.max)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        // Exact, including signed zero: no intermediate rounding adjustment.
        loadDouble(&code, sum)
        demote(&code)
        code.op(WasmOpcode.return)
        code.end()

        // An inexact even sum moves to the adjacent odd f64 in the exact
        // result's direction. Nearest-even demotion now rounds only once.
        code.localGet(residual)
        code.i64Const(Int64.min)
        code.op(WasmOpcode.i64And)
        code.localGet(sum)
        code.i64Const(Int64.min)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eq)
        code.openIf(result: .i64)
        code.localGet(sum)
        code.i64Const(1)
        code.op(WasmOpcode.i64Add)
        code.elseBranch()
        code.localGet(sum)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.end()
        code.op(WasmOpcode.f64ReinterpretI64)
        demote(&code)
    }

    /// Compute positive spacing from the unbiased magnitude, keeping the raw-bit ABI.
    static func emitUlpBody(_ code: inout WasmCode, exponentLocal: Int, fractionBits: Int) {
        let maxExponent: Int64 = fractionBits == 52 ? 2047 : 255
        code.localGet(0)
        code.i64Const(Int64(fractionBits))
        code.op(WasmOpcode.i64ShrU)
        code.i64Const(maxExponent)
        code.op(WasmOpcode.i64And)
        code.localTee(exponentLocal)
        code.i64Const(maxExponent)
        code.op(WasmOpcode.i64Eq)
        code.openIf()
        // Infinity has infinite spacing; NaN remains NaN.
        code.localGet(0)
        code.i64Const((Int64(1) << fractionBits) - 1)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        code.i64Const(maxExponent << fractionBits)
        code.elseBranch()
        code.i64Const((maxExponent << fractionBits) | (1 << (fractionBits - 1)))
        code.end()
        code.op(WasmOpcode.return)
        code.end()

        code.localGet(exponentLocal)
        code.i64Const(1)
        code.op(WasmOpcode.i64LeU)
        code.returnIf(1)

        code.localGet(exponentLocal)
        code.i64Const(Int64(fractionBits))
        code.op(WasmOpcode.i64LeU)
        code.openIf(result: .i64)
        code.i64Const(1)
        code.localGet(exponentLocal)
        code.i64Const(1)
        code.op(WasmOpcode.i64Sub)
        code.op(WasmOpcode.i64Shl)
        code.elseBranch()
        code.localGet(exponentLocal)
        code.i64Const(Int64(fractionBits))
        code.op(WasmOpcode.i64Sub)
        code.i64Const(Int64(fractionBits))
        code.op(WasmOpcode.i64Shl)
        code.end()
    }
}

private let bitwiseABI = RuntimeABISectionBuilder("Bitwise")

public extension RuntimeABISpec {
    static let opFloorDivSpec: RuntimeABIFunctionSpec = bitwiseABI.th("kk_op_floor_div", "lhs rhs outThrown")
    static let opLfloorDivSpec: RuntimeABIFunctionSpec = bitwiseABI.th("kk_op_lfloor_div", "lhs rhs outThrown")
    static let opFloorModSpec: RuntimeABIFunctionSpec = bitwiseABI.th("kk_op_floor_mod", "lhs rhs outThrown")
    static let opLfloorModSpec: RuntimeABIFunctionSpec = bitwiseABI.th("kk_op_lfloor_mod", "lhs rhs outThrown")

    static let bitwiseFunctions: [RuntimeABIFunctionSpec] = [
        bitwiseABI.nt("kk_bitwise_and", "a b"),
        bitwiseABI.nt("kk_bitwise_or", "a b"),
        bitwiseABI.nt("kk_bitwise_xor", "a b"),
        bitwiseABI.nt("kk_op_inv", "a"),
        bitwiseABI.nt("kk_op_shl", "a b"),
        bitwiseABI.nt("kk_op_shr", "a b"),
        bitwiseABI.nt("kk_op_ushr", "a b"),
        bitwiseABI.nt("kk_op_dmul", "a b"),
        bitwiseABI.nt("kk_op_eq", "lhs rhs"),
        bitwiseABI.nt("kk_op_ne", "lhs rhs"),
        bitwiseABI.nt("kk_op_lt", "lhs rhs"),
        bitwiseABI.nt("kk_op_le", "lhs rhs"),
        bitwiseABI.nt("kk_op_gt", "lhs rhs"),
        bitwiseABI.nt("kk_op_ge", "lhs rhs"),
        bitwiseABI.nt("kk_op_ult", "lhs rhs"),
        bitwiseABI.nt("kk_op_ule", "lhs rhs"),
        bitwiseABI.nt("kk_op_ugt", "lhs rhs"),
        bitwiseABI.nt("kk_op_uge", "lhs rhs"),
        bitwiseABI.th("kk_op_div", "lhs rhs outThrown"),
        opFloorDivSpec,
        opLfloorDivSpec,
        bitwiseABI.th("kk_op_mod", "lhs rhs outThrown"),
        opFloorModSpec,
        opLfloorModSpec,
        // UInt/ULong/UByte/UShort division and remainder. Reinterprets both operands
        // as unsigned (UInt(bitPattern:)) instead of the plain signed division
        // kk_op_div/kk_op_mod use, which misreads ULong values with the high bit
        // set (>= 2^63) as negative.
        bitwiseABI.th("kk_op_udiv", "lhs rhs outThrown"),
        bitwiseABI.th("kk_op_urem", "lhs rhs outThrown"),
    ]
}

private let booleanABI = RuntimeABISectionBuilder("Boolean")

public extension RuntimeABISpec {
    static let booleanFunctions: [RuntimeABIFunctionSpec] = [
        booleanABI.nt("kk_op_not", "value"),
    ]
}

private let valueBoxingABI = RuntimeABISectionBuilder("Boxing")

public extension RuntimeABISpec {
    static let boxingFunctions: [RuntimeABIFunctionSpec] = [
        valueBoxingABI.nt("kk_box_unit", "value"),
        valueBoxingABI.nt("kk_box_int", "value"),
        valueBoxingABI.nt("kk_box_uint", "value"),
        valueBoxingABI.nt("kk_box_byte", "value"),
        valueBoxingABI.nt("kk_box_short", "value"),
        valueBoxingABI.nt("kk_box_ubyte", "value"),
        valueBoxingABI.nt("kk_box_ushort", "value"),
        valueBoxingABI.nt("kk_box_bool", "value"),
        valueBoxingABI.nt("kk_lateinit_is_initialized", "value"),
        valueBoxingABI.th("kk_lateinit_get_or_throw", "value propertyName outThrown"),
        valueBoxingABI.nt("kk_unbox_int", "obj"),
        valueBoxingABI.nt("kk_unbox_bool", "obj"),
        valueBoxingABI.nt("kk_box_long", "value"),
        valueBoxingABI.nt("kk_box_ulong", "value"),
        valueBoxingABI.nt("kk_box_long_nonnull", "value"),
        valueBoxingABI.nt("kk_box_ulong_nonnull", "value"),
        valueBoxingABI.nt("kk_box_float", "value"),
        valueBoxingABI.nt("kk_box_double", "value"),
        valueBoxingABI.nt("kk_box_double_nonnull", "value"),
        valueBoxingABI.nt("kk_box_char", "value"),
        valueBoxingABI.nt("kk_unbox_long", "obj"),
        valueBoxingABI.nt("kk_unbox_ulong", "obj"),
        valueBoxingABI.nt("kk_unbox_float", "obj"),
        valueBoxingABI.nt("kk_unbox_double", "obj"),
        valueBoxingABI.nt("kk_unbox_double_nonnull", "obj"),
        valueBoxingABI.nt("kk_unbox_char", "obj"),
        valueBoxingABI.nt("kk_tag_value_class_box", "boxedRaw classID"),
        valueBoxingABI.nt("kk_value_class_box_primitive", "payload classID isUnsigned isStatic"),
        valueBoxingABI.nt("kk_value_class_box", "payload classID"),
        valueBoxingABI.nt("kk_value_class_unbox", "rawValue classID"),
    ]
}

private let charABI = RuntimeABISectionBuilder("Char")

public extension RuntimeABISpec {
    static let charFunctions: [RuntimeABIFunctionSpec] = [
        charABI.nt(RuntimeRangeFactory.charClosed.rawValue, "startValue endValue"),
        charABI.nt("kk_char_compareTo", "lhsRaw rhsRaw"),
        charABI.nt("__kk_char_unicode_category", "code"),
        charABI.nt("__kk_char_is_uppercase", "code"),
        charABI.nt("__kk_char_is_lowercase", "code"),
    ]
}

private let durationABI = RuntimeABISectionBuilder("Duration")

public extension RuntimeABISpec {

    static let durationFunctions: [RuntimeABIFunctionSpec] = [
        durationABI.nt("kk_duration_inWholeMilliseconds", "durationRaw"),
        durationABI.th("kk_duration_inWholeNanoseconds", "durationRaw"),
        durationABI.th("kk_duration_toDuration_long", "value unitOrdinal"),
        durationABI.th("kk_duration_plus", "lhsRaw rhsRaw"),
        durationABI.nt("__kk_time_source_mark_now_boxed", "receiver"),
        durationABI.nt("__kk_time_source_monotonic_mark_now_boxed", "receiver"),
        durationABI.nt("__kk_time_mark_now_reading_nanos"),
        durationABI.nt("__kk_time_source_mark_now", "receiver"),
        durationABI.nt("__kk_time_source_monotonic_mark_now", "receiver"),
        durationABI.nt("__kk_time_source_as_clock", "sourceRaw originRaw"),
    ]
}

private let mathABI = RuntimeABISectionBuilder("Math")

public extension RuntimeABISpec {
    static let mathFunctions: [RuntimeABIFunctionSpec] = [
        mathABI.nt("__kk_math_sqrt", "value"),
        mathABI.nt("__kk_math_pow", "base exp"),
        mathABI.nt("__kk_math_pow_float", "base exp"),
        mathABI.nt("__kk_math_pow_int", "base exp"),
        mathABI.nt("__kk_math_pow_float_int", "base exp"),
        mathABI.nt("__kk_math_IEEErem", "x y"),
        mathABI.nt("__kk_math_IEEErem_float", "x y"),
        mathABI.nt("__kk_math_nextTowards", "from to"),
        mathABI.nt("__kk_math_nextTowards_float", "from to"),
        mathABI.nt("__kk_math_scalb", "value scaleFactor"),
        mathABI.nt("__kk_math_scalb_float", "value scaleFactor"),
        mathABI.nt("__kk_math_fma", "a b c"),
        mathABI.nt("__kk_math_fma_float", "a b c"),
        mathABI.nt("__kk_math_ceil", "value"),
        mathABI.nt("__kk_math_floor", "value"),
        mathABI.nt("__kk_math_round", "value"),
        // Note: Each trig entry is spelled out individually rather than generated
        // programmatically. This repetition is intentional — the ABI spec must be
        // a plain, auditable list so that any ABI-breaking change is visible in
        // code review as a concrete diff, not hidden behind abstraction.
        mathABI.nt("__kk_math_sin", "value"),
        mathABI.nt("__kk_math_cos", "value"),
        mathABI.nt("__kk_math_tan", "value"),
        mathABI.nt("__kk_math_asin", "value"),
        mathABI.nt("__kk_math_acos", "value"),
        mathABI.nt("__kk_math_atan", "value"),
        mathABI.nt("__kk_math_atan2", "y x"),
        mathABI.nt("__kk_math_exp", "value"),
        mathABI.nt("__kk_math_expm1", "value"),
        mathABI.nt("__kk_math_ln", "value"),
        mathABI.nt("__kk_math_ln1p", "value"),
        mathABI.nt("__kk_math_log2", "value"),
        mathABI.nt("__kk_math_log10", "value"),
        mathABI.nt("__kk_math_log", "x base"),
        mathABI.nt("__kk_math_hypot", "x y"),
        mathABI.nt("__kk_math_sqrt_float", "value"),
        mathABI.nt("__kk_math_hypot_float", "x y"),
        mathABI.th("__kk_float_roundToInt", "value outThrown"),
        mathABI.th("__kk_double_roundToInt", "value outThrown"),
        mathABI.th("__kk_float_roundToLong", "value outThrown"),
        mathABI.th("__kk_double_roundToLong", "value outThrown"),
        mathABI.nt("__kk_double_ulp", "value"),
        mathABI.nt("__kk_float_ulp", "value"),
        mathABI.nt("__kk_math_truncate", "value"),
        mathABI.nt("__kk_math_acosh", "value"),
        mathABI.nt("__kk_math_asinh", "value"),
        mathABI.nt("__kk_math_atanh", "value"),
        mathABI.nt("__kk_math_sinh", "value"),
        mathABI.nt("__kk_math_cosh", "value"),
        mathABI.nt("__kk_math_tanh", "value"),
        mathABI.nt("__kk_math_cbrt", "value"),
        mathABI.nt("__kk_math_cbrt_float", "value"),
    ]
}

private let numericConversionABI = RuntimeABISectionBuilder("NumericConversion")

public extension RuntimeABISpec {
    static let primitiveNumericConversionFunctions: [RuntimeABIFunctionSpec] = [
        numericConversionABI.nt("kk_primitive_identity", "value"),
        numericConversionABI.nt("kk_int_to_float", "value"),
        numericConversionABI.nt("kk_int_to_byte", "value"),
        numericConversionABI.nt("kk_int_to_short", "value"),
        numericConversionABI.nt("kk_long_to_int", "value"),
        numericConversionABI.nt("kk_long_to_float", "value"),
        numericConversionABI.nt("kk_long_to_double", "value"),
        numericConversionABI.nt("kk_double_to_float", "value"),
        numericConversionABI.nt("kk_long_to_byte", "value"),
        numericConversionABI.nt("kk_long_to_short", "value"),
        numericConversionABI.nt("kk_int_to_ubyte", "value"),
        numericConversionABI.nt("kk_int_to_ushort", "value"),
        numericConversionABI.nt("kk_long_to_ubyte", "value"),
        numericConversionABI.nt("kk_long_to_ushort", "value"),
        numericConversionABI.nt("kk_uint_to_ubyte", "value"),
        numericConversionABI.nt("kk_uint_to_ushort", "value"),
        numericConversionABI.nt("kk_ulong_to_ubyte", "value"),
        numericConversionABI.nt("kk_ulong_to_ushort", "value"),
        numericConversionABI.nt("kk_ubyte_to_int", "value"),
        numericConversionABI.nt("kk_ushort_to_int", "value"),
        numericConversionABI.nt("kk_ubyte_to_long", "value"),
        numericConversionABI.nt("kk_ushort_to_long", "value"),
        numericConversionABI.nt("kk_ubyte_to_uint", "value"),
        numericConversionABI.nt("kk_ushort_to_uint", "value"),
        numericConversionABI.nt("kk_ubyte_to_ulong", "value"),
        numericConversionABI.nt("kk_ushort_to_ulong", "value"),
        numericConversionABI.nt("kk_uint_to_float", "value"),
        numericConversionABI.nt("kk_uint_to_double", "value"),
        numericConversionABI.nt("kk_ulong_to_float", "value"),
        numericConversionABI.nt("kk_ulong_to_double", "value"),
        numericConversionABI.nt("kk_ubyte_to_float", "value"),
        numericConversionABI.nt("kk_ubyte_to_double", "value"),
        numericConversionABI.nt("kk_ushort_to_float", "value"),
        numericConversionABI.nt("kk_ushort_to_double", "value"),
        numericConversionABI.nt("kk_ubyte_to_ushort", "value"),
        numericConversionABI.nt("kk_ushort_to_ubyte", "value"),
        numericConversionABI.nt("kk_byte_to_ubyte", "value"),
        numericConversionABI.nt("kk_short_to_ubyte", "value"),
        numericConversionABI.nt("kk_uint_to_byte", "value"),
        numericConversionABI.nt("kk_uint_to_short", "value"),
        numericConversionABI.nt("kk_ulong_to_byte", "value"),
        numericConversionABI.nt("kk_ulong_to_short", "value"),
        numericConversionABI.nt("kk_ubyte_to_byte", "value"),
        numericConversionABI.nt("kk_ubyte_to_short", "value"),
        numericConversionABI.nt("kk_ushort_to_byte", "value"),
        numericConversionABI.nt("kk_ushort_to_short", "value"),
        numericConversionABI.nt("kk_int_to_char", "value"),
        numericConversionABI.nt("kk_number_to_primitive", "receiver slot targetKindRaw:int32"),
    ]
}

private let operatorABI = RuntimeABISectionBuilder("TypeCheck")
private let operatorReflectionABI = RuntimeABISectionBuilder("Reflection")

public extension RuntimeABISpec {
    static let opIsSpec: RuntimeABIFunctionSpec = operatorABI.nt("kk_op_is", "value typeToken")

    static let operatorFunctions: [RuntimeABIFunctionSpec] = [
        operatorABI.nt("kk_type_register_super", "childTypeId superTypeId"),
        operatorABI.nt("kk_type_register_iface", "childTypeId ifaceTypeId"),
        operatorABI.nt("kk_object_register_itable_iface", "objectRaw ifaceTypeId ifaceSlot"),
        operatorABI.nt("kk_object_register_itable_method", "objectRaw ifaceSlot methodSlot functionRaw"),
        operatorABI.nt("kk_object_register_vtable_method", "objectRaw methodSlot functionRaw"),
        operatorABI.nt("kk_object_register_equals_override", "objectRaw functionRaw"),
        operatorABI.nt("kk_object_register_hashcode_override", "objectRaw functionRaw"),
        operatorABI.nt("kk_object_register_any_to_string", "objectRaw functionRaw"),
        operatorABI.nt("kk_value_class_register_any_to_string", "classID functionRaw"),
        operatorABI.nt("__kk_kclass_create", "typeToken nameHint"),
        operatorABI.nt("__kk_kclass_create_array", "typeToken nameHint component"),
        operatorABI.nt("__kk_kclass_of", "value fallbackToken nameHint"),
        operatorABI.th("__kk_kclass_simple_name", "kclassRaw"),
        operatorABI.th("__kk_kclass_qualified_name", "kclassRaw"),
        operatorABI.th("__kk_kclass_register_display_name", "typeToken displayNameRaw"),
        operatorABI.th("__kk_kclass_register_cast_name", "typeToken castNameRaw"),
        operatorABI.nt("__kk_kclass_register_object", "typeToken objectRaw initializerRaw"),
        operatorABI.th("__kk_kclass_object_instance", "kclassRaw outThrown"),
        operatorABI.nt("__kk_kclass_register_sealed_subclass", "typeToken subclassToken nameHint"),
        operatorABI.nt("__kk_kclass_sealed_subclasses", "kclassRaw"),
        operatorABI.th("__kk_kclass_register_metadata", "typeToken qualifiedNameRaw simpleNameRaw supertypeNameRaw flags fieldCount memberCount constructorCount"),
        operatorABI.nt("__kk_kclass_register_type_parameter", "typeToken index identity nameRaw varianceOrdinal isReified upperBoundsRaw"),
        operatorABI.nt("__kk_kclass_register_enclosing_metadata", "typeToken enclosingClassNameRaw declaringClassNameRaw memberKind memberNameRaw memberSignatureRaw"),
        operatorABI.nt("__kk_kclass_is_data", "kclassRaw"),
        operatorABI.nt("__kk_kclass_is_sealed", "kclassRaw"),
        operatorABI.nt("__kk_kclass_is_value", "kclassRaw"),
        operatorABI.nt("__kk_kclass_is_interface", "kclassRaw"),
        operatorABI.nt("__kk_kclass_is_object", "kclassRaw"),
        operatorABI.nt("__kk_kclass_is_enum", "kclassRaw"),
        operatorABI.nt("__kk_kclass_is_abstract", "kclassRaw"),
        operatorABI.nt("__kk_kclass_is_inner", "kclassRaw"),
        operatorABI.nt("__kk_kclass_is_companion", "kclassRaw"),
        operatorABI.nt("__kk_kclass_is_fun", "kclassRaw"),
        operatorReflectionABI.th("__kk_kclass_get_annotations_typed", "kclassRaw outThrown"),
        operatorReflectionABI.th("__kk_kclass_find_annotation_typed", "kclassRaw typeToken outThrown"),
        operatorReflectionABI.nt("__kk_kclass_register_annotation_factory", "typeToken fqNameRaw argsEncodedRaw argCount factory"),
        operatorReflectionABI.nt("__kk_kclass_is_runtime", "raw"),
        operatorReflectionABI.nt("__kk_kclass_get_annotations", "kclassRaw"),
        operatorReflectionABI.nt("__kk_kclass_find_associated_object", "kclassRaw keyNameRaw"),
        operatorReflectionABI.nt("__kk_kclass_register_single_annotation", "typeToken fqNameRaw argsEncodedRaw argCount"),
        operatorReflectionABI.nt("__kk_annotation_mark_reflection_materialized", "raw"),
        operatorReflectionABI.nt("__kk_annotation_reflection_materialized", "raw"),
        operatorReflectionABI.nt("__kk_annotation_proxy_array_to_string", "arrayRaw", ret: .opaquePointer),
        operatorReflectionABI.nt("__kk_annotation_proxy_kclass_to_string", "kclassRaw", ret: .opaquePointer),
        operatorReflectionABI.nt("__kk_annotation_jvm_class_tostring", "kclassRaw", ret: .opaquePointer),
        operatorABI.th("__kk_kclass_isInstance", "kclassRaw valueRaw"),
        operatorABI.nt("__kk_java_class_isInstance", "classRaw valueRaw"),
        operatorABI.nt("__kk_java_class_is_assignable_from", "classRaw otherClassRaw"),
        operatorABI.th("__kk_kclass_cast", "kclassRaw valueRaw outThrown"),
        operatorABI.nt("__kk_kclass_safeCast", "kclassRaw valueRaw"),
        operatorABI.nt("__kk_java_class_get_declared_methods", "classRaw"),
        operatorABI.nt("__kk_java_class_get_methods", "classRaw"),
        operatorABI.nt("__kk_java_class_get_declared_method", "classRaw nameRaw parameterTypesRaw"),
        operatorABI.nt("__kk_java_class_get_declared_field", "classRaw nameRaw"),
        operatorABI.nt("__kk_java_class_get_field", "classRaw nameRaw"),
        operatorReflectionABI.th("__kk_java_class_get_annotations_typed", "classRaw outThrown"),
        operatorReflectionABI.nt("__kk_java_class_register_inherited_annotation", "annotationNameRaw"),
        operatorABI.nt("__kk_java_class_get_name", "classRaw"),
        operatorABI.nt("__kk_java_class_get_modifiers", "classRaw"),
        operatorABI.nt("__kk_java_class_identity_token", "classRaw"),
        operatorABI.nt("__kk_class_simple_name", "classRaw"),
        operatorABI.nt("__kk_class_superclass", "classRaw"),
        operatorABI.nt("__kk_class_interfaces", "classRaw"),
        operatorABI.nt("__kk_class_is_array", "classRaw"),
        operatorABI.nt("__kk_class_is_primitive", "classRaw"),
        operatorABI.nt("__kk_class_is_enum", "classRaw"),
        operatorABI.nt("__kk_class_component_type", "classRaw"),
        operatorABI.nt("__kk_class_is_interface", "classRaw"),        operatorABI.nt("__kk_java_class_register_declared_method", "typeToken methodNameRaw signatureRaw flags"),
        operatorABI.nt("__kk_java_class_register_declared_field", "typeToken fieldNameRaw"),
        operatorReflectionABI.nt("__kk_java_field_register_single_annotation", "typeToken fieldNameRaw fqNameRaw argsEncodedRaw argCount"),
        operatorReflectionABI.nt("__kk_java_field_register_annotation_factory", "typeToken fieldNameRaw fqNameRaw argsEncodedRaw argCount factory"),
        operatorReflectionABI.th("__kk_java_field_get_annotations_typed", "fieldRaw outThrown"),
        operatorABI.nt("__kk_java_field_get_name", "fieldRaw"),
        operatorABI.nt("__kk_java_method_get_name", "methodRaw"),
        operatorABI.nt("__kk_java_method_get_return_type", "methodRaw"),
        operatorABI.nt("__kk_java_method_is_synthetic", "methodRaw"),
        operatorABI.nt("__kk_java_method_get_parameter_types", "methodRaw"),
        operatorABI.th("__kk_kclass_members", "kclassRaw"),
        operatorABI.th("__kk_kclass_constructors", "kclassRaw"),
        operatorABI.th("__kk_kclass_nested_classes", "kclassRaw"),
        operatorABI.nt("__kk_kclass_companion_object", "kclassRaw"),
        operatorABI.nt("__kk_kclass_register_companion", "typeToken companionToken companionNameRaw"),
        operatorABI.nt("__kk_kclass_register_nested_class", "typeToken nestedToken nestedNameRaw"),
        operatorABI.th("__kk_kclass_primary_constructor", "kclassRaw"),

        operatorABI.th("__kk_kclass_properties", "kclassRaw"),
        operatorABI.th("__kk_kclass_member_properties", "kclassRaw"),
        operatorABI.th("__kk_kclass_declared_member_properties", "kclassRaw"),
        operatorABI.th("__kk_kclass_functions", "kclassRaw"),
        operatorABI.th("__kk_kclass_member_functions", "kclassRaw"),
        operatorABI.th("__kk_kclass_declared_member_functions", "kclassRaw"),
        operatorABI.nt("__kk_kclass_register_member_extension", "kclassRaw memberRaw"),
        operatorABI.th("__kk_kclass_member_extension_properties", "kclassRaw"),
        operatorABI.th("__kk_kclass_declared_member_extension_properties", "kclassRaw"),
        operatorABI.th("__kk_kclass_member_extension_functions", "kclassRaw"),
        operatorABI.th("__kk_kclass_declared_member_extension_functions", "kclassRaw"),
        operatorABI.nt("__kk_ktype_is_runtime", "raw"),
        operatorABI.th("__kk_ktype_get_annotations_typed", "raw outThrown"),
        operatorABI.nt("__kk_ktype_create", "classifierRaw argsRaw isNullable"),
        operatorABI.nt("__kk_ktype_with_nullability", "ktypeRaw isNullable"),
        operatorABI.nt("__kk_ktype_component_descriptor", "ktypeRaw"),
        operatorABI.nt("__kk_ktypeparameter_create", "identity nameRaw varianceOrdinal isReified"),
        operatorABI.nt("__kk_ktypeparameter_set_upper_bounds", "parameterRaw boundsRaw"),
        operatorABI.nt("__kk_ktypeparameter_is_runtime", "parameterRaw"),
        operatorABI.nt("__kk_ktypeparameter_get_name", "parameterRaw"),
        operatorABI.nt("__kk_ktypeprojection_create", "typeRaw varianceOrdinal"),
        operatorABI.th("__kk_ktypeprojection_create_checked", "varianceOrdinal typeRaw outThrown"),
        operatorABI.nt("__kk_ktypeprojection_star"),
        operatorABI.nt("__kk_ktypeprojection_get_variance", "projectionRaw"),
        operatorABI.nt("__kk_ktypeprojection_get_type", "projectionRaw"),
        operatorABI.nt("kk_typeof", "typeToken nameHint argsRaw isNullable"),
        opIsSpec,
        operatorABI.th("kk_op_cast", "value typeToken outThrown"),
        operatorABI.th("kk_op_cast_erased_return", "value typeToken outThrown"),
        operatorABI.nt("kk_op_safe_cast", "value typeToken"),
        operatorABI.th("kk_array_op_cast", "value typeToken componentType outThrown"),
        operatorABI.nt("kk_array_op_safe_cast", "value typeToken componentType"),
        operatorABI.nt("kk_op_contains", "container element"),
    ]
}

private let randomABI = RuntimeABISectionBuilder("Random")

public extension RuntimeABISpec {
    static let randomFunctions: [RuntimeABIFunctionSpec] = [
        randomABI.nt("__kk_random_seed_entropy"),
        randomABI.th("__kk_random_nextInt_rangeObject", "receiver range outThrown"),
        randomABI.th("__kk_random_nextLong_rangeObject", "receiver range outThrown"),
        randomABI.th("__kk_random_nextULong_ulongRange", "receiver range outThrown"),
        randomABI.th("__kk_random_nextUInt_uintRange", "receiver range outThrown"),
        randomABI.nt("__kk_secure_random_get_instance"),
        randomABI.nt("__kk_secure_random_set_seed", "receiver seed"),
        randomABI.nt("__kk_secure_random_generate_seed", "receiver size"),
        randomABI.nt("__kk_secure_random_next_bytes", "receiver array"),
    ]
}

/// Runtime link identities of the concrete range factory ABI. These
/// constructors return runtime handles, not the scalar bound representation.
public enum RuntimeRangeFactory: String, CaseIterable, Sendable {
    case intClosed = "__kk_op_rangeTo"
    case intOpen = "__kk_op_rangeUntil"
    case longClosed = "__kk_long_rangeTo"
    case longOpen = "__kk_long_rangeUntil"
    case charClosed = "__kk_char_rangeTo"
    case charOpen = "__kk_char_rangeUntil"
    case uintClosed = "__kk_uint_rangeTo"
    case uintOpen = "__kk_uint_rangeUntil"
    case ulongClosed = "__kk_ulong_rangeTo"
    case ulongOpen = "__kk_op_ulong_rangeUntil"
    case floatClosed = "__kk_float_rangeTo"
    case floatOpen = "__kk_float_rangeUntil"
    case doubleClosed = "__kk_double_rangeTo"
    case doubleOpen = "__kk_double_rangeUntil"
}

private let rangeABI = RuntimeABISectionBuilder("Range")

public extension RuntimeABISpec {
    static let rangeFunctions: [RuntimeABIFunctionSpec] = [
        rangeABI.nt("__kk_floating_range_endpoint_or_null", "rangeRaw endpoint"),
        rangeABI.nt(RuntimeRangeFactory.doubleClosed.rawValue, "a b"),
        rangeABI.nt(RuntimeRangeFactory.floatClosed.rawValue, "a b"),
        rangeABI.nt(RuntimeRangeFactory.doubleOpen.rawValue, "a b"),
        rangeABI.nt(RuntimeRangeFactory.floatOpen.rawValue, "a b"),
        rangeABI.nt("__kk_double_range_start", "rangeRaw"),
        rangeABI.nt("__kk_double_range_endInclusive", "rangeRaw"),
        rangeABI.nt("__kk_float_range_start", "rangeRaw"),
        rangeABI.nt("__kk_float_range_endInclusive", "rangeRaw"),
        rangeABI.nt("__kk_double_range_contains", "rangeRaw value"),
        rangeABI.nt("__kk_float_range_contains", "rangeRaw value"),
        rangeABI.nt("__kk_double_range_isEmpty", "rangeRaw"),
        rangeABI.nt("__kk_float_range_isEmpty", "rangeRaw"),
        rangeABI.nt("__kk_double_range_lessThanOrEquals", "rangeRaw a b"),
        rangeABI.nt("__kk_float_range_lessThanOrEquals", "rangeRaw a b"),
        rangeABI.nt("__kk_floating_range_contains_or_null", "rangeRaw value"),
        rangeABI.nt("__kk_floating_range_isEmpty_or_null", "rangeRaw"),
        rangeABI.nt("__kk_floating_range_lessThanOrEquals_or_null", "rangeRaw a b"),
        rangeABI.th("__kk_double_coerceIn_range", "value rangeRaw outThrown"),
        rangeABI.th("__kk_float_coerceIn_range", "value rangeRaw outThrown"),
        rangeABI.nt(RuntimeRangeFactory.intClosed.rawValue, "a b"),
        rangeABI.nt(RuntimeRangeFactory.intOpen.rawValue, "a b"),
        rangeABI.nt(RuntimeRangeFactory.ulongOpen.rawValue, "a b"),
        rangeABI.nt(RuntimeRangeFactory.longOpen.rawValue, "a b"),
        rangeABI.nt(RuntimeRangeFactory.charOpen.rawValue, "a b"),
        rangeABI.nt(RuntimeRangeFactory.uintOpen.rawValue, "a b"),
        rangeABI.nt("__kk_op_downTo", "a b"),
        rangeABI.th("__kk_op_step", "rangeRaw stepVal outThrown"),
        rangeABI.nt("__kk_range_first", "rangeRaw"),
        rangeABI.nt("__kk_range_last", "rangeRaw"),
        rangeABI.th("__kk_range_first_orThrow", "rangeRaw outThrown"),
        rangeABI.th("__kk_range_last_orThrow", "rangeRaw outThrown"),
        rangeABI.nt("__kk_long_range_firstOrNull", "rangeRaw"),
        rangeABI.nt("__kk_long_range_lastOrNull", "rangeRaw"),
        rangeABI.th("__kk_range_endExclusive", "rangeRaw outThrown"),
        rangeABI.nt("__kk_range_count", "rangeRaw"),
        rangeABI.nt("__kk_range_contains", "rangeRaw value"),
        rangeABI.nt("__kk_range_isEmpty", "rangeRaw"),
        rangeABI.nt("__kk_range_sum", "rangeRaw"),
        rangeABI.nt("__kk_range_toList", "rangeRaw"),
        rangeABI.nt("__kk_ulong_range_iterator", "rangeRaw"),
        rangeABI.nt("__kk_ulong_range_hasNext", "iterRaw"),
        rangeABI.nt("__kk_ulong_range_next", "iterRaw"),
        rangeABI.th("__kk_range_forEach", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_map", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.nt("__kk_range_step", "rangeRaw"),
        rangeABI.th("__kk_range_mapIndexed", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_mapNotNull", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_filter", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_filterIndexed", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_filterNot", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_reduce", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_reduceIndexed", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_fold", "rangeRaw initialValue lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_foldIndexed", "rangeRaw initialValue lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_find", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_findLast", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_first_predicate", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_firstOrNull_predicate", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_last_predicate", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_lastOrNull_predicate", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_any", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_all", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_none", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_range_chunked", "rangeRaw size outThrown"),
        rangeABI.th("__kk_range_windowed", "rangeRaw size step partialWindows outThrown"),
        rangeABI.nt("__kk_range_reversed", "rangeRaw"),
        rangeABI.th("__kk_int_progression_fromClosedRange", "receiverRaw rangeStart rangeEnd step outThrown"),
        rangeABI.th("__kk_long_progression_fromClosedRange", "receiverRaw rangeStart rangeEnd step outThrown"),
        rangeABI.th("__kk_uint_progression_fromClosedRange", "receiverRaw rangeStart rangeEnd step outThrown"),
        rangeABI.th("__kk_ulong_progression_fromClosedRange", "receiverRaw rangeStart rangeEnd step outThrown"),
        rangeABI.th("__kk_char_progression_fromClosedRange", "receiverRaw rangeStart rangeEnd step outThrown"),
        rangeABI.nt(RuntimeRangeFactory.longClosed.rawValue, "lhs rhs"),
        rangeABI.nt("__kk_long_range_step", "rangeRaw"),
        rangeABI.nt("__kk_long_range_iterator", "rangeRaw"),
        rangeABI.nt("__kk_long_range_toList", "rangeRaw"),
        rangeABI.th("__kk_long_range_randomOrNull", "rangeRaw"),
        rangeABI.th("__kk_long_range_randomOrNull_random", "rangeRaw randomRaw"),
        rangeABI.th("__kk_long_range_forEach", "rangeRaw fnPtr closureRaw outThrown"),
        rangeABI.th("__kk_long_range_map", "rangeRaw fnPtr closureRaw outThrown"),
        rangeABI.th("__kk_long_range_random", "rangeRaw outThrown"),
        rangeABI.th("__kk_long_range_random_random", "rangeRaw randomRaw outThrown"),
        rangeABI.nt(RuntimeRangeFactory.uintClosed.rawValue, "lhs rhs"),
        rangeABI.nt("__kk_uint_downTo", "lhs rhs"),
        rangeABI.nt("__kk_uint_step", "rangeRaw stepValue"),
        rangeABI.nt("__kk_uint_range_iterator", "rangeRaw"),
        rangeABI.nt("__kk_uint_range_hasNext", "iterRaw"),
        rangeABI.nt("__kk_uint_range_next", "iterRaw"),
        rangeABI.nt(RuntimeRangeFactory.ulongClosed.rawValue, "lhs rhs"),
        rangeABI.nt("__kk_ulong_downTo", "lhs rhs"),
        rangeABI.nt("__kk_ulong_step", "rangeRaw stepValue"),
        rangeABI.th("__kk_char_range_step", "rangeRaw stepVal outThrown"),
        rangeABI.nt("__kk_char_range_toList", "rangeRaw"),
        rangeABI.th("__kk_char_range_forEach", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_char_range_take", "rangeRaw n outThrown"),
        rangeABI.th("__kk_char_range_drop", "rangeRaw n outThrown"),
        rangeABI.nt("__kk_char_range_sorted", "rangeRaw"),
        rangeABI.th("__kk_char_range_randomOrNull", "rangeRaw"),
        rangeABI.th("__kk_char_range_randomOrNull_random", "rangeRaw randomRaw"),
        rangeABI.th("__kk_char_range_random", "rangeRaw outThrown"),
        rangeABI.th("__kk_char_range_random_random", "rangeRaw randomRaw outThrown"),
        rangeABI.th("__kk_range_firstOrNull", "rangeRaw"),
        rangeABI.th("__kk_range_lastOrNull", "rangeRaw"),
        rangeABI.th("__kk_range_randomOrNull", "rangeRaw"),
        rangeABI.th("__kk_range_randomOrNull_random", "rangeRaw randomRaw"),
        rangeABI.th("__kk_range_random", "rangeRaw outThrown"),
        rangeABI.th("__kk_range_random_random", "rangeRaw randomRaw outThrown"),
        rangeABI.th("__kk_uint_range_first_orThrow", "rangeRaw outThrown"),
        rangeABI.th("__kk_uint_range_last_orThrow", "rangeRaw outThrown"),
        rangeABI.nt("__kk_uint_range_step", "rangeRaw"),
        rangeABI.th("__kk_uint_range_forEach", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_uint_range_reduce", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_uint_range_reduceIndexed", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_uint_range_fold", "rangeRaw initialValue lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_uint_range_foldIndexed", "rangeRaw initialValue lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_uint_range_find", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_uint_range_findLast", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_uint_range_first_predicate", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_uint_range_firstOrNull_predicate", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_uint_range_last_predicate", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_uint_range_lastOrNull_predicate", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_uint_range_randomOrNull", "rangeRaw"),
        rangeABI.th("__kk_uint_range_randomOrNull_random", "rangeRaw randomRaw"),
        rangeABI.th("__kk_uint_range_random", "rangeRaw outThrown"),
        rangeABI.th("__kk_uint_range_random_random", "rangeRaw randomRaw outThrown"),
        rangeABI.th("__kk_uint_range_any", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_uint_range_all", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_uint_range_none", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_uint_range_chunked", "rangeRaw size outThrown"),
        rangeABI.th("__kk_uint_range_windowed", "rangeRaw size step partialWindows outThrown"),
        rangeABI.th("__kk_ulong_range_first_orThrow", "rangeRaw outThrown"),
        rangeABI.th("__kk_ulong_range_last_orThrow", "rangeRaw outThrown"),
        rangeABI.nt("__kk_ulong_range_step", "rangeRaw"),
        rangeABI.th("__kk_ulong_range_forEach", "rangeRaw lambdaRaw captureRaw outThrown"),
        rangeABI.th("__kk_ulong_range_randomOrNull", "rangeRaw"),
        rangeABI.th("__kk_ulong_range_randomOrNull_random", "rangeRaw randomRaw"),
        rangeABI.th("__kk_ulong_range_random", "rangeRaw outThrown"),
        rangeABI.th("__kk_ulong_range_random_random", "rangeRaw randomRaw outThrown"),
        rangeABI.th("__kk_ulong_range_chunked", "rangeRaw size outThrown"),
        rangeABI.th("__kk_ulong_range_windowed", "rangeRaw size step partialWindows outThrown"),
    ]
}

private let staticPrimitiveBoxingABI = RuntimeABISectionBuilder("Boxing")

public extension RuntimeABISpec {
    static let staticPrimitiveBoxingFunctions: [RuntimeABIFunctionSpec] = [
        staticPrimitiveBoxingABI.nt("kk_box_int_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_box_byte_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_box_short_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_box_uint_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_box_ubyte_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_box_ushort_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_box_bool_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_box_long_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_box_long_nonnull_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_box_ulong_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_box_ulong_nonnull_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_box_float_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_box_double_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_box_double_nonnull_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_box_char_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_unbox_int_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_unbox_bool_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_unbox_long_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_unbox_ulong_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_unbox_float_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_unbox_double_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_unbox_double_nonnull_static", "value"),
        staticPrimitiveBoxingABI.nt("kk_unbox_char_static", "value"),
    ]
}

private let comparatorABI = RuntimeABISectionBuilder("Comparator")

public extension RuntimeABISpec {
    static let comparatorFunctions: [RuntimeABIFunctionSpec] = [
        comparatorABI.th("__kk_compare_with_comparator", "comparator a b outThrown"),
        comparatorABI.th("__kk_comparable_compareTo", "lhsRaw rhsRaw outThrown"),
        // `String.CASE_INSENSITIVE_ORDER` stays runtime backed: it is a companion
        // `val`, so every read has to observe the same comparator instance
        // (BUG-036/BUG-154), which the runtime singleton guarantees.
        comparatorABI.th("kk_string_case_insensitive_order_trampoline", "closureRaw a b outThrown"),
        comparatorABI.th("__kk_string_case_insensitive_order"),
        comparatorABI.nt("kk_primitive_compareTo", "lhsRaw rhsRaw kindRaw:int32"),
    ]
}

public extension RuntimeABISpec {
    static var rawBooleanReturnCalleeNames: Set<String> {
        Set(allFunctions.lazy.filter(\.returnsRawBoolean).map(\.name))
    }
}

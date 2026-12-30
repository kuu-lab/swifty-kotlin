#if canImport(Testing)
@testable import CompilerCore
import Testing

struct KIRRuntimeFunction: Sendable {
    private let linkName: String

    static let arrayNewChecked = Self(linkName: "kk_array_new_checked")
    static let arrayGet = Self(linkName: "kk_array_get")
    static let arrayGetInbounds = Self(linkName: "kk_array_get_inbounds")
    static let arraySet = Self(linkName: "kk_array_set")
    static let objectNew = Self(linkName: "kk_object_new")
    static let objectTypeID = Self(linkName: "kk_object_type_id")
    static let registerITableInterface = Self(linkName: "kk_object_register_itable_iface")
    static let registerITableMethod = Self(linkName: "kk_object_register_itable_method")
    static let abortUnreachable = Self(linkName: "kk_abort_unreachable")
    static let lateinitGetOrThrow = Self(linkName: "kk_lateinit_get_or_throw")
    static let lateinitIsInitialized = Self(linkName: "kk_lateinit_is_initialized")

    static func functionInvoke(arity: Int) -> Self {
        Self(linkName: arity == 1 ? "kk_function_invoke" : "kk_function_invoke_\(arity)")
    }

    static func functionCreate(arity: Int) -> Self {
        Self(linkName: "kk_function_create_\(arity)")
    }

    static let functionTagArity = Self(linkName: "kk_function_value_tag_arity")
    static let functionSetDescription = Self(linkName: "__kk_function_set_description")
    static let functionCopyDescription = Self(linkName: "__kk_function_copy_description")
    static let callableName = Self(linkName: "__kk_kcallable_get_name")
    static let tagKFunction = Self(linkName: "kk_callable_ref_tag_kfunction")
    static let tagKProperty = Self(linkName: "kk_callable_ref_tag_kproperty")
    static let kcallableRegister = Self(linkName: "__kk_kcallable_register")
    static let callableRefSetIdentity = Self(linkName: "__kk_callable_ref_set_identity")
    static let callableAdapterSetIdentity = Self(linkName: "__kk_callable_adapter_set_identity")
    static let kClassCreate = Self(linkName: "__kk_kclass_create")
    static let kClassCreateArray = Self(linkName: "__kk_kclass_create_array")
    static let arrayComponentType = Self(linkName: "__kk_array_component_type")
    static let arrayComponentElement = Self(linkName: "__kk_array_component_element")
    static let kClassOf = Self(linkName: "__kk_kclass_of")
    static let kClassFindAssociatedObject = Self(linkName: "__kk_kclass_find_associated_object")
    static let kClassMetadata = Self(linkName: "__kk_kclass_register_metadata")
    static let kClassRegisterSealedSubclass = Self(linkName: "__kk_kclass_register_sealed_subclass")
    static let kClassCast = Self(linkName: "__kk_kclass_cast")
    static let kClassSafeCast = Self(linkName: "__kk_kclass_safeCast")
    static let observableCreate = Self(linkName: "kk_observable_create")
    static let opIs = Self(linkName: "kk_op_is")
    static let opCast = Self(linkName: "kk_op_cast")
    static let opSafeCast = Self(linkName: "kk_op_safe_cast")
    static let rangeFirst = Self(linkName: "__kk_range_first")
    static let rangeLast = Self(linkName: "__kk_range_last")
    static let floatingRangeEndpoint = Self(linkName: "__kk_floating_range_endpoint_or_null")
    static let doubleRangeStart = Self(linkName: "__kk_double_range_start")
    static let doubleRangeEndInclusive = Self(linkName: "__kk_double_range_endInclusive")
    static let floatRangeStart = Self(linkName: "__kk_float_range_start")
    static let floatRangeEndInclusive = Self(linkName: "__kk_float_range_endInclusive")
    static let unboxInt = Self(linkName: "kk_unbox_int")
    static let unboxDouble = Self(linkName: "kk_unbox_double")
    static let unboxFloat = Self(linkName: "kk_unbox_float")
    static let doubleToFloat = Self(linkName: "kk_double_to_float")
    static let floatToDoubleBits = Self(linkName: "__kk_float_to_double_bits")
    static let intToByte = Self(linkName: "kk_int_to_byte")
    static let intToShort = Self(linkName: "kk_int_to_short")
    static let intToUByte = Self(linkName: "kk_int_to_ubyte")
    static let intToUShort = Self(linkName: "kk_int_to_ushort")
    static let intToChar = Self(linkName: "kk_int_to_char")
    static let regexCreateWithOption = Self(linkName: "__kk_regex_create_with_option_flat")
    static let regexCreateWithOptions = Self(linkName: "__kk_regex_create_with_options_flat")
    static let mapGet = Self(linkName: "__kk_map_get")
    static let mapIsEmpty = Self(linkName: "__kk_map_is_empty")
    static let mapKeys = Self(linkName: "__kk_map_keys")
    static let printRaw = Self(linkName: "__kk_print_raw")

    func name(in interner: StringInterner) -> InternedString {
        interner.intern(linkName)
    }
}

struct KIRCallSite {
    let index: Int
    let symbol: SymbolID?
    let callee: InternedString
    let arguments: [KIRExprID]
    let result: KIRExprID?
    let canThrow: Bool
    let thrownResult: KIRExprID?
}

func kirCalls(in body: [KIRInstruction]) -> [KIRCallSite] {
    body.enumerated().compactMap { index, instruction in
        guard case let .call(symbol, callee, arguments, result, canThrow, thrownResult, _, _) = instruction
        else { return nil }
        return KIRCallSite(
            index: index, symbol: symbol, callee: callee, arguments: arguments,
            result: result, canThrow: canThrow, thrownResult: thrownResult
        )
    }
}

func kirCalls(
    to runtime: KIRRuntimeFunction,
    in body: [KIRInstruction],
    interner: StringInterner
) -> [KIRCallSite] {
    let callee = runtime.name(in: interner)
    return kirCalls(in: body).filter { $0.callee == callee }
}

func kirCalls(to symbol: SymbolID, in body: [KIRInstruction]) -> [KIRCallSite] {
    kirCalls(in: body).filter { $0.symbol == symbol }
}

func kirFunctionCreationCalls(in body: [KIRInstruction], interner: StringInterner) -> [KIRCallSite] {
    // Include unsupported arities so negative assertions catch an accidental
    // object-creation call even when its runtime export does not exist.
    kirCalls(in: body).filter { interner.resolve($0.callee).hasPrefix("kk_function_create_") }
}

func kClassExtensionGetter(named name: String, in context: CompilationContext) throws -> SymbolID {
    let sema = try #require(context.sema)
    let property = try #require(sema.symbols.lookup(
        fqName: ["kotlin", "reflect", name].map(context.interner.intern)
    ))
    return try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
}

func isKIRPrintCallee(
    _ callee: InternedString, interner: StringInterner, includeRawPrint: Bool = true
) -> Bool {
    callee == interner.intern("println")
        || (includeRawPrint && callee == KIRRuntimeFunction.printRaw.name(in: interner))
        || interner.resolve(callee).hasPrefix("kk_println")
}
#endif

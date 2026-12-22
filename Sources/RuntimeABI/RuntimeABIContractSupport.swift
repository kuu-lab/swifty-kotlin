import Foundation

public enum RuntimeABIExterns {
    public struct ExternDecl: Equatable, Sendable {
        public let name: String
        public let parameterTypes: [String]
        public let returnType: String

        public init(name: String, parameterTypes: [String], returnType: String) {
            self.name = name
            self.parameterTypes = parameterTypes
            self.returnType = returnType
        }

        public init(spec: RuntimeABIFunctionSpec) {
            self.init(
                name: spec.name,
                parameterTypes: spec.parameterTypeStrings,
                returnType: spec.returnTypeString
            )
        }
    }

    public static let allExterns = RuntimeABISpec.allFunctions.map(ExternDecl.init(spec:))

    private static let externsByName: [String: ExternDecl] = Dictionary(
        uniqueKeysWithValues: allExterns.map { ($0.name, $0) }
    )

    public static func externDecl(named name: String) -> ExternDecl? {
        externsByName[name]
    }
}

struct RuntimeABISectionBuilder: Sendable {
    let section: String

    init(_ section: String) {
        self.section = section
    }

    func th(
        _ name: String,
        _ parameters: String = "",
        ret: RuntimeABICType = .intptr,
        raw: Bool = false
    ) -> RuntimeABIFunctionSpec {
        make(name, parameters, ret: ret, raw: raw, isThrowing: true)
    }

    func nt(
        _ name: String,
        _ parameters: String = "",
        ret: RuntimeABICType = .intptr,
        raw: Bool = false
    ) -> RuntimeABIFunctionSpec {
        make(name, parameters, ret: ret, raw: raw, isThrowing: false)
    }

    private func make(
        _ name: String,
        _ parameters: String,
        ret: RuntimeABICType,
        raw: Bool,
        isThrowing: Bool
    ) -> RuntimeABIFunctionSpec {
        RuntimeABIFunctionSpec(
            name: name,
            parameters: Self.parse(parameters, specName: name),
            returnType: ret,
            section: section,
            isThrowing: isThrowing,
            returnsRawBoolean: raw
        )
    }

    private static let typeByToken: [String: RuntimeABICType] = Dictionary(
        uniqueKeysWithValues: RuntimeABICType.allCases.map { (String(describing: $0), $0) }
    )

    static func parse(_ text: String, specName: String) -> [RuntimeABIParameter] {
        text.split(separator: " ").map { token in
            let parts = token.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            let name = String(parts[0])
            guard !name.isEmpty else {
                preconditionFailure("RuntimeABISectionBuilder: empty parameter name in \(specName): '\(text)'")
            }
            guard parts.count == 2 else {
                return RuntimeABIParameter(name: name, type: name == "outThrown" ? .nullableIntptrPointer : .intptr)
            }
            guard let type = typeByToken[String(parts[1])] else {
                preconditionFailure("RuntimeABISectionBuilder: unknown type '\(parts[1])' in \(specName): '\(text)'")
            }
            return RuntimeABIParameter(name: name, type: type)
        }
    }
}

public enum RuntimeABITargetLayout: Int, Codable, Sendable {
    case pointer32 = 32
    case pointer64 = 64
}

public enum RuntimeABIContractError: Error, Equatable, Sendable {
    case unsupportedSchema(Int)
    case specVersionMismatch(expected: String, actual: String)
    case targetLayoutMismatch
    case declarationMismatch
    case invalidReceiverCount
    case invalidParameter(String)
}

// Shared with ParserProofs.Contracts.RuntimeABISnapshot. Width describes the
// target's default address space and intptr_t. The producer supplies it.
public struct RuntimeABISnapshot: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let specVersion: String
    public let targetLayout: RuntimeABITargetLayout
    public let declarations: [RuntimeABIFunctionSpec]

    public static func current(targetLayout: RuntimeABITargetLayout) -> Self {
        Self(
            schemaVersion: currentSchemaVersion,
            specVersion: RuntimeABISpec.specVersion,
            targetLayout: targetLayout,
            declarations: RuntimeABISpec.allFunctions
        )
    }

    public static func readCurrent(_ data: Data, targetLayout: RuntimeABITargetLayout) throws -> Self {
        let decoder = JSONDecoder()
        let version = try decoder.decode(Version.self, from: data)
        guard version.schemaVersion == currentSchemaVersion else {
            throw RuntimeABIContractError.unsupportedSchema(version.schemaVersion)
        }
        guard version.specVersion == RuntimeABISpec.specVersion else {
            throw RuntimeABIContractError.specVersionMismatch(
                expected: RuntimeABISpec.specVersion, actual: version.specVersion
            )
        }
        let snapshot = try decoder.decode(Self.self, from: data)
        guard snapshot.targetLayout == targetLayout else {
            throw RuntimeABIContractError.targetLayoutMismatch
        }
        guard snapshot.declarations == RuntimeABISpec.allFunctions else {
            throw RuntimeABIContractError.declarationMismatch
        }
        return snapshot
    }

    private struct Version: Decodable {
        let schemaVersion: Int
        let specVersion: String
    }
}

public extension RuntimeABISpec {
    static func generateCHeader() -> String {
        var lines: [String] = []
        lines.append("#ifndef KK_RUNTIME_ABI_H")
        lines.append("#define KK_RUNTIME_ABI_H")
        lines.append("")
        lines.append("#include <stdint.h>")
        lines.append("#include <stddef.h>")
        lines.append("")
        lines.append("/* KSwiftK Runtime C ABI \u{2013} spec \(specVersion) */")
        lines.append("/* Auto-generated from RuntimeABISpec. Do NOT edit manually. */")
        lines.append("")
        lines.append("typedef struct KTypeInfo KTypeInfo;")
        lines.append("")

        var currentSection = ""
        for spec in allFunctions {
            if spec.section != currentSection {
                currentSection = spec.section
                lines.append("")
                lines.append("/* --- \(currentSection) --- */")
            }
            lines.append(spec.cDeclaration)
        }

        lines.append("")
        lines.append("#endif /* KK_RUNTIME_ABI_H */")
        lines.append("")
        return lines.joined(separator: "\n")
    }
}

private let abiDelegateFunctions = RuntimeABISectionBuilder("Delegate")
private let abiCoroutine = RuntimeABISectionBuilder("Coroutine")

public extension RuntimeABISpec {
    static let suspendFunctionInvokeSpec: RuntimeABIFunctionSpec = abiCoroutine.th("kk_suspend_function_invoke", "functionRaw arg continuation outThrown")
    static let suspendFunctionInvoke0Spec: RuntimeABIFunctionSpec = abiCoroutine.th("kk_suspend_function_invoke_0", "functionRaw continuation outThrown")
    static let suspendFunctionInvoke2Spec: RuntimeABIFunctionSpec = abiCoroutine.th("kk_suspend_function_invoke_2", "functionRaw arg1 arg2 continuation outThrown")
    static let suspendFunctionCreateSpec: RuntimeABIFunctionSpec = abiCoroutine.nt("kk_suspend_function_create", "bodyRaw closureRaw arity entryPointRaw")
    static let suspendFunctionInvoke3Spec: RuntimeABIFunctionSpec = abiCoroutine.th("kk_suspend_function_invoke_3", "functionRaw arg1 arg2 arg3 continuation outThrown")

    static let delegateFunctions: [RuntimeABIFunctionSpec] = [
        abiDelegateFunctions.nt("__kk_lazy_sync_lock", "handle"),
        abiDelegateFunctions.nt("__kk_lazy_sync_unlock", "handle"),
        abiDelegateFunctions.nt("kk_function_value_tag_arity", "functionRaw functionTypePayload"),
        abiDelegateFunctions.th("kk_function_invoke", "functionRaw arg outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_0", "functionRaw outThrown"),
        suspendFunctionInvokeSpec,
        suspendFunctionInvoke0Spec,
        suspendFunctionInvoke2Spec,
        suspendFunctionCreateSpec,
        suspendFunctionInvoke3Spec,
        abiCoroutine.th("kk_suspend_function_invoke_4", "functionRaw arg1 arg2 arg3 arg4 continuation outThrown"),
        abiCoroutine.th("kk_suspend_function_invoke_5", "functionRaw arg1 arg2 arg3 arg4 arg5 continuation outThrown"),
        abiCoroutine.th("kk_suspend_function_invoke_6", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 continuation outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_2", "functionRaw arg1 arg2 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_3", "functionRaw arg1 arg2 arg3 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_4", "functionRaw arg1 arg2 arg3 arg4 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_5", "functionRaw arg1 arg2 arg3 arg4 arg5 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_6", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_7", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_8", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 arg8 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_9", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 arg8 arg9 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_10", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 arg8 arg9 arg10 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_11", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 arg8 arg9 arg10 arg11 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_12", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 arg8 arg9 arg10 arg11 arg12 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_13", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 arg8 arg9 arg10 arg11 arg12 arg13 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_14", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 arg8 arg9 arg10 arg11 arg12 arg13 arg14 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_15", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 arg8 arg9 arg10 arg11 arg12 arg13 arg14 arg15 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_16", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 arg8 arg9 arg10 arg11 arg12 arg13 arg14 arg15 arg16 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_17", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 arg8 arg9 arg10 arg11 arg12 arg13 arg14 arg15 arg16 arg17 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_18", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 arg8 arg9 arg10 arg11 arg12 arg13 arg14 arg15 arg16 arg17 arg18 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_19", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 arg8 arg9 arg10 arg11 arg12 arg13 arg14 arg15 arg16 arg17 arg18 arg19 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_20", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 arg8 arg9 arg10 arg11 arg12 arg13 arg14 arg15 arg16 arg17 arg18 arg19 arg20 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_21", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 arg8 arg9 arg10 arg11 arg12 arg13 arg14 arg15 arg16 arg17 arg18 arg19 arg20 arg21 outThrown"),
        abiDelegateFunctions.th("kk_function_invoke_22", "functionRaw arg1 arg2 arg3 arg4 arg5 arg6 arg7 arg8 arg9 arg10 arg11 arg12 arg13 arg14 arg15 arg16 arg17 arg18 arg19 arg20 arg21 arg22 outThrown"),
    ] + [
        abiDelegateFunctions.th("kk_function_create_0", "bodyRaw closureRaw outThrown"),
        abiDelegateFunctions.th("kk_function_create_1", "bodyRaw closureRaw outThrown"),
        abiDelegateFunctions.nt("kk_function_value_fn_ptr", "functionRaw"),
        abiDelegateFunctions.nt("kk_function_value_closure_raw", "functionRaw"),
        abiDelegateFunctions.th("kk_function_create_2", "bodyRaw closureRaw outThrown"),
        abiDelegateFunctions.th("kk_function_create_3", "bodyRaw closureRaw outThrown"),
        abiDelegateFunctions.th("kk_function_create_4", "bodyRaw closureRaw outThrown"),
        abiDelegateFunctions.th("kk_function_create_5", "bodyRaw closureRaw outThrown"),
        abiDelegateFunctions.th("kk_function_create_6", "bodyRaw closureRaw outThrown"),
    ]
}

private let abiEnumFunctions = RuntimeABISectionBuilder("Enum")

public extension RuntimeABISpec {
    static let enumFunctions: [RuntimeABIFunctionSpec] = [
        abiEnumFunctions.nt("kk_enum_hash_code", "ordinal classID"),
        abiEnumFunctions.nt("kk_enum_compareTo", "ordinal otherOrdinal"),
    ]
}

private let abiReflectionFunctions = RuntimeABISectionBuilder("Reflection")

public extension RuntimeABISpec {
    static let kParameterFunctions: [RuntimeABIFunctionSpec] = [
        abiReflectionFunctions.nt("__kk_kparameter_set_array_component", "parameterRaw component"),
        // KUU-1364: the 4th argument is a RuntimeKParameterFlags bitmask
        // (bit0 = isOptional, bit1 = isVararg) — the signature is unchanged
        // so older artifacts keep passing 0/1 and simply lack the vararg bit.
        abiReflectionFunctions.nt("__kk_kparameter_create_typed", "index nameRaw typeRaw flags kind typeToken callableOwner"),
        abiReflectionFunctions.nt("__kk_kparameter_set_type", "parameterRaw typeRaw"),
        abiReflectionFunctions.nt("__kk_kparameter_get_index", "handle"),
        abiReflectionFunctions.nt("__kk_kparameter_get_name", "handle"),
        abiReflectionFunctions.nt("__kk_kparameter_get_type", "handle"),
        abiReflectionFunctions.nt("__kk_kparameter_is_optional", "handle"),
        abiReflectionFunctions.nt("__kk_kparameter_get_kind", "handle"),
        abiReflectionFunctions.nt("__kk_kparameter_is_vararg", "handle"),
        abiReflectionFunctions.nt("__kk_kparameter_is_runtime", "raw"),
        abiReflectionFunctions.th("__kk_kparameter_get_annotations_typed", "parameterRaw outThrown"),
    ]

    static let kFunctionFunctions: [RuntimeABIFunctionSpec] = [
        abiReflectionFunctions.nt("__kk_kcallable_register_annotation_factory", "callableRaw fqNameRaw argsEncodedRaw argCount factory"),
        abiReflectionFunctions.th("__kk_kcallable_get_annotations_typed", "callableRaw outThrown"),
        abiReflectionFunctions.nt("__kk_kcallable_register_single_annotation", "callableRaw fqNameRaw argsEncodedRaw argCount"),
        abiReflectionFunctions.nt("__kk_kcallable_register", "raw invoker environment parameters typeParameters flags visibility setterInvoker setterParameters"),
        abiReflectionFunctions.nt("__kk_kcallable_register_return_type", "raw returnTypeKTypeRaw"),
        abiReflectionFunctions.nt("__kk_kcallable_set_visibility", "raw visibilityOrdinal"),
        abiReflectionFunctions.nt("__kk_kcallable_is_runtime", "raw"),
        abiReflectionFunctions.nt("__kk_kcallable_get_metadata", "raw member"),
        abiReflectionFunctions.th("__kk_kcallable_call", "raw arguments outThrown"),
        abiReflectionFunctions.th("__kk_kcallable_call_by", "raw arguments outThrown"),
        abiReflectionFunctions.th("__kk_java_class_get_constructor", "classRaw parameterTypesRaw outThrown"),
        abiReflectionFunctions.th("__kk_java_constructor_new_instance", "constructorRaw argumentsRaw outThrown"),
        abiReflectionFunctions.nt("__kk_kfunction_create", "nameRaw arity returnTypeRaw flags fnPtr closureRaw"),
        abiReflectionFunctions.nt("__kk_kfunction_create_full", "nameRaw arity returnTypeRaw flags fnPtr closureRaw paramListRaw typeStringRaw"),
        abiReflectionFunctions.nt("__kk_kcallable_get_name", "handle"),
        abiReflectionFunctions.nt("__kk_kcallable_get_return_type", "handle"),
        abiReflectionFunctions.nt("__kk_kfunction_is_suspend", "handle"),
        // KUU-1357: KFunction modifier flags packed in the create/tag `flags`
        // argument (bit1=inline, bit2=operator, bit3=infix, bit4=external).
        abiReflectionFunctions.nt("__kk_kfunction_is_inline", "handle"),
        abiReflectionFunctions.nt("__kk_kfunction_is_operator", "handle"),
        abiReflectionFunctions.nt("__kk_kfunction_is_infix", "handle"),
        abiReflectionFunctions.nt("__kk_kfunction_is_external", "handle"),
        abiReflectionFunctions.nt("__kk_kfunction_get_parameters", "handle"),
        abiReflectionFunctions.nt("__kk_kfunction_get_value_parameters", "handle"),
        abiReflectionFunctions.nt("__kk_kfunction_get_type", "handle"),
        abiReflectionFunctions.th("__kk_kconstructor_create", "nameRaw arity returnTypeRaw fnPtr isPrimary visibilityRaw declaringClassRaw"),
        abiReflectionFunctions.nt("__kk_kconstructor_set_parameter_type", "constructorRaw index typeToken"),
        abiReflectionFunctions.nt("__kk_kconstructor_set_jvm_visibility", "constructorRaw visibilityOrdinal"),
    ]

    static let callableRefFunctions: [RuntimeABIFunctionSpec] = [
        abiReflectionFunctions.nt("__kk_function_copy_description", "source target", ret: .void),
        abiReflectionFunctions.nt("__kk_function_set_description", "value descriptionRaw identity", ret: .void),
        abiReflectionFunctions.nt("kk_callable_ref_tag_kfunction", "callable name returnType arity flags"),
        abiReflectionFunctions.nt("__kk_callable_ref_set_identity", "callable targetRaw capturesRaw", ret: .void),
        abiReflectionFunctions.nt("__kk_function_value_set_callable_ref_identity", "callable targetRaw capturesRaw arity kind flags", ret: .void),
        abiReflectionFunctions.nt("__kk_reflection_member_set_identity", "member targetRaw returnTypeRaw arity kind flags", ret: .void),
        abiReflectionFunctions.nt("__kk_callable_adapter_set_identity", "callable samInterfaceTypeID targetRaw capturesRaw arity flags returnTypeRaw", ret: .void),
        abiReflectionFunctions.nt("__kk_sam_adapter_set_identity", "callable interfaceTypeID targetRaw capturesRaw arity flags", ret: .void),
        abiReflectionFunctions.nt("kk_callable_ref_tag_kproperty", "callable name returnType arity"),
    ]
}

private let abiKPropertyStubSupport = RuntimeABISectionBuilder("Delegate")

public extension RuntimeABISpec {
    static let kPropertyStubFunctions: [RuntimeABIFunctionSpec] = [
        abiKPropertyStubSupport.nt("__kk_kproperty_stub_create", "nameStr returnTypeStr"),
        abiKPropertyStubSupport.nt("__kk_kproperty_stub_create_cached", "nameStr returnTypeStr identityStr"),
        abiKPropertyStubSupport.nt("__kk_kproperty_stub_create_cached_typed", "nameRaw returnTypeRaw identityRaw returnTypeKTypeRaw arity isMutable"),
        abiKPropertyStubSupport.nt("__kk_kproperty_stub_create_local", "nameStr returnTypeStr identityStr isMutable"),
        abiKPropertyStubSupport.nt("__kk_kproperty_stub_create_member", "nameRaw returnTypeRaw arity isMutable"),
        abiKPropertyStubSupport.nt("__kk_kproperty_stub_set_delegate", "handle delegateRaw"),
        abiKPropertyStubSupport.th("__kk_kproperty0_get", "raw interfaceTypeID methodSlot outThrown"),
        abiKPropertyStubSupport.th("__kk_kproperty_get_delegate", "raw interfaceTypeID methodSlot arg0 arg1 arity outThrown"),
    ]
}

private let abiNumericConversion = RuntimeABISectionBuilder("NumericConversion")
private let coroutineABI = RuntimeABISectionBuilder("Coroutine")

private let arraySpecialBridgeFunctions: [RuntimeABIFunctionSpec] = [
    abiNumericConversion.th("kk_bits_to_double", "value", ret: .double),
    abiNumericConversion.th("kk_bits_to_float", "value", ret: .float),
    abiNumericConversion.th("kk_double_to_bits", "value:double"),
    abiNumericConversion.th("kk_float_to_bits", "value:float"),
]

private let minMaxFloatDoubleBridgeFunctions: [RuntimeABIFunctionSpec] = [
    abiNumericConversion.nt("kk_min_float", "aBits bBits"),
    abiNumericConversion.nt("kk_max_float", "aBits bBits"),
    abiNumericConversion.nt("kk_min_double", "aBits bBits"),
    abiNumericConversion.nt("kk_max_double", "aBits bBits"),
]

private let coroutineOnlyBridgeFunctions: [RuntimeABIFunctionSpec] = [
    coroutineABI.nt("__kk_flow_stopped"),
    coroutineABI.th("kk_supervisor_scope_new"),
]

public extension RuntimeABISpec {
    static let runtimeOnlyBridgeFunctions: [RuntimeABIFunctionSpec] =
        arraySpecialBridgeFunctions
        + minMaxFloatDoubleBridgeFunctions
        + coroutineOnlyBridgeFunctions
}

extension StdlibSurfaceSpec {
    static func list(
        _ memberName: String,
        _ arity: Int,
        _ runtimeLinkName: String,
        returnStrategy: StdlibSurfaceReturnStrategy,
        lambdaExpectation: StdlibSurfaceLambdaExpectation
    ) -> StdlibSurfaceSpec {
        StdlibSurfaceSpec(
            package: .kotlinCollections,
            ownerKind: .list,
            memberName: memberName,
            arity: StdlibSurfaceArity(arity...arity),
            runtimeLinkName: runtimeLinkName,
            returnStrategy: returnStrategy,
            lambdaExpectation: lambdaExpectation
        )
    }

    static func sequence(
        _ memberName: String,
        _ arity: Int,
        _ runtimeLinkName: String,
        returnStrategy: StdlibSurfaceReturnStrategy,
        lambdaExpectation: StdlibSurfaceLambdaExpectation
    ) -> StdlibSurfaceSpec {
        StdlibSurfaceSpec(
            package: .kotlinSequences,
            ownerKind: .sequence,
            memberName: memberName,
            arity: StdlibSurfaceArity(arity...arity),
            runtimeLinkName: runtimeLinkName,
            returnStrategy: returnStrategy,
            lambdaExpectation: lambdaExpectation
        )
    }
}

extension StdlibSurfaceSpec {
    static let listHOFMembers: [StdlibSurfaceSpec] = [
        list("forEach", 1, "kk_list_forEach", returnStrategy: .unit, lambdaExpectation: .receiverElement(argumentIndex: 0, returnStrategy: .unit)),
        list("firstNotNullOf", 1, "__kk_iterable_firstNotNullOf", returnStrategy: .any, lambdaExpectation: .receiverElement(argumentIndex: 0, returnStrategy: .nullableAny)),
        list("firstNotNullOfOrNull", 1, "__kk_iterable_firstNotNullOfOrNull", returnStrategy: .nullableAny, lambdaExpectation: .receiverElement(argumentIndex: 0, returnStrategy: .nullableAny)),
        list("maxOfOrNull", 1, "kk_list_maxOfOrNull", returnStrategy: .nullableAny, lambdaExpectation: .receiverElement(argumentIndex: 0, returnStrategy: .any)),
    ]
}

extension StdlibSurfaceSpec {
    static let mapHOFMembers: [StdlibSurfaceSpec] = []
}

extension StdlibSurfaceSpec {
    static let sequenceHOFMembers: [StdlibSurfaceSpec] = [
        sequence("map", 1, "kk_sequence_map", returnStrategy: .sequence, lambdaExpectation: .receiverElement(argumentIndex: 0, returnStrategy: .any)),
        sequence("filter", 1, "kk_sequence_filter", returnStrategy: .sequence, lambdaExpectation: .receiverElement(argumentIndex: 0, returnStrategy: .boolean)),
        sequence("filterNot", 1, "kk_sequence_filterNot", returnStrategy: .sequence, lambdaExpectation: .receiverElement(argumentIndex: 0, returnStrategy: .boolean)),
        sequence("mapNotNull", 1, "kk_sequence_mapNotNull", returnStrategy: .sequence, lambdaExpectation: .receiverElement(argumentIndex: 0, returnStrategy: .nullableAny)),
        sequence("flatMap", 1, "kk_sequence_flatMap", returnStrategy: .sequence, lambdaExpectation: .receiverElement(argumentIndex: 0, returnStrategy: .any)),
        sequence("flatMapIndexed", 1, "kk_sequence_flatMapIndexed", returnStrategy: .sequence, lambdaExpectation: .indexedReceiverElement(argumentIndex: 0, returnStrategy: .any)),
        sequence("plus", 1, "kk_sequence_plus", returnStrategy: .sequence, lambdaExpectation: .none),
        sequence("plusElement", 1, "kk_sequence_plus_element", returnStrategy: .sequence, lambdaExpectation: .none),
        sequence("contains", 1, "kk_sequence_contains", returnStrategy: .boolean, lambdaExpectation: .none),
        sequence("indexOf", 1, "kk_sequence_indexOf", returnStrategy: .int, lambdaExpectation: .none),
        sequence("constrainOnce", 0, "kk_sequence_constrainOnce", returnStrategy: .sequence, lambdaExpectation: .none),
        sequence("count", 0, "kk_sequence_count", returnStrategy: .int, lambdaExpectation: .none),
        sequence("elementAt", 1, "kk_sequence_elementAt", returnStrategy: .receiver, lambdaExpectation: .none),
        sequence("elementAtOrElse", 2, "kk_sequence_elementAtOrElse", returnStrategy: .receiver, lambdaExpectation: .none),
        sequence("sortedDescending", 0, "kk_sequence_sortedDescending", returnStrategy: .sequence, lambdaExpectation: .none),
        sequence("shuffled", 0, "kk_sequence_shuffled", returnStrategy: .sequence, lambdaExpectation: .none),
        sequence("shuffled", 1, "kk_sequence_shuffled_random", returnStrategy: .sequence, lambdaExpectation: .none),
        sequence("elementAtOrNull", 1, "kk_sequence_elementAtOrNull", returnStrategy: .nullableAny, lambdaExpectation: .none),
        sequence("max", 0, "kk_sequence_max", returnStrategy: .receiverElement, lambdaExpectation: .none),
        sequence("maxOrNull", 0, "kk_sequence_maxOrNull", returnStrategy: .nullableAny, lambdaExpectation: .none),
        sequence("minOrNull", 0, "kk_sequence_minOrNull", returnStrategy: .nullableAny, lambdaExpectation: .none),
        sequence("none", 0, "kk_sequence_none", returnStrategy: .boolean, lambdaExpectation: .none),
        sequence("none", 1, "kk_sequence_none", returnStrategy: .boolean, lambdaExpectation: .receiverElement(argumentIndex: 0, returnStrategy: .boolean)),
        sequence("first", 0, "kk_sequence_first", returnStrategy: .receiverElement, lambdaExpectation: .none),
        sequence("firstOrNull", 0, "kk_sequence_firstOrNull", returnStrategy: .nullableReceiverElement, lambdaExpectation: .none),
        sequence("indexOfLast", 1, "kk_sequence_indexOfLast", returnStrategy: .int, lambdaExpectation: .receiverElement(argumentIndex: 0, returnStrategy: .boolean)),
        sequence("indexOfFirst", 1, "kk_sequence_indexOfFirst", returnStrategy: .int, lambdaExpectation: .receiverElement(argumentIndex: 0, returnStrategy: .boolean)),
        sequence("min", 0, "kk_sequence_min", returnStrategy: .any, lambdaExpectation: .none),
        sequence("onEach", 1, "kk_sequence_onEach", returnStrategy: .sequence, lambdaExpectation: .receiverElement(argumentIndex: 0, returnStrategy: .unit)),
        sequence("onEachIndexed", 1, "kk_sequence_onEachIndexed", returnStrategy: .sequence, lambdaExpectation: .indexedReceiverElement(argumentIndex: 0, returnStrategy: .unit)),
        sequence("mapIndexed", 1, "kk_sequence_mapIndexed", returnStrategy: .sequence, lambdaExpectation: .indexedReceiverElement(argumentIndex: 0, returnStrategy: .any)),
        sequence("mapIndexedNotNull", 1, "kk_sequence_mapIndexedNotNull", returnStrategy: .sequence, lambdaExpectation: .indexedReceiverElement(argumentIndex: 0, returnStrategy: .nullableAny)),
        sequence("filterIndexed", 1, "kk_sequence_filterIndexed", returnStrategy: .sequence, lambdaExpectation: .indexedReceiverElement(argumentIndex: 0, returnStrategy: .boolean)),
        sequence("filterNotNull", 0, "kk_sequence_filterNotNull", returnStrategy: .sequence, lambdaExpectation: .none),
        sequence("requireNoNulls", 0, "kk_sequence_requireNoNulls", returnStrategy: .sequence, lambdaExpectation: .none),
        sequence("minus", 1, "kk_sequence_minus", returnStrategy: .sequence, lambdaExpectation: .none),
    ]
}

extension StdlibSurfaceSpec {
    static let setHOFMembers: [StdlibSurfaceSpec] = []
}

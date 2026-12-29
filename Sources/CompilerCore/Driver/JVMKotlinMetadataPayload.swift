import Foundation

struct JVMKotlinSuspendFunction {
    struct Parameter {
        let name: String?
        let isNullable: Bool
        let sourceType: String?
    }

    let name: String
    let result: JVMValueType
    let sourceResult: String?
    let parameters: [Parameter]
    let receiverIsNullable: Bool?
    let typeParameters: [JVMKotlinFunction.TypeParameter]
}

struct JVMKotlinFunction {
    static let valueOperators: Set<String> = ["plus", "minus", "times", "div", "rem", "compareTo"]

    struct TypeParameter {
        let name: String
        let bounds: [String]
    }

    struct Parameter {
        /// Root function-type facts from actual Kotlin metadata. Ordinary
        /// class/type-parameter source text never supplies callback authority.
        struct CallbackShape: Equatable {
            let isNullable: Bool
            let isComposable: Bool
            let contextParameterCount: Int

            var usesComposableABI: Bool { !isNullable && isComposable }
            var usesInlineContextABI: Bool { !isNullable && !isComposable && contextParameterCount > 0 }
        }

        let name: String?
        let sourceType: String
        let isVararg: Bool
        let hasDefaultValue: Bool
        var isCrossinline = false
        var isNoinline = false
        let callbackShape: CallbackShape?
        let containsFunctionType: Bool

        init(name: String?, sourceType: String, isVararg: Bool, hasDefaultValue: Bool,
             isCrossinline: Bool = false, isNoinline: Bool = false, callbackShape: CallbackShape? = nil,
             containsFunctionType: Bool = false) {
            self.name = name
            self.sourceType = sourceType
            self.isVararg = isVararg
            self.hasDefaultValue = hasDefaultValue
            self.isCrossinline = isCrossinline
            self.isNoinline = isNoinline
            self.callbackShape = callbackShape
            self.containsFunctionType = containsFunctionType || callbackShape != nil
        }
    }

    let name: String
    let jvmName: String?
    let descriptor: String?
    let result: String
    let parameters: [Parameter]
    let typeParameters: [TypeParameter]
    let contextParameters: [Parameter]
    let receiver: String?
    let isSuspend: Bool
    var isInline = false
    var isOperator = false
    var isInfix = false
    var valueOperatorParameterDescriptors: [String]?
    var valueMemberParameterDescriptors: [String]?
    var mangledMemberParameterDescriptors: [String]?
    var mangledExtensionReceiverDescriptor: String?
    var isGenericFinalGetter = false
    var hasStableFinalParameters = false
    var resultContainsFunctionType = false
    var receiverContainsFunctionType = false

    var containsFunctionTypes: Bool {
        resultContainsFunctionType || receiverContainsFunctionType || parameters.contains(where: \.containsFunctionType)
    }
    var leadingParameterCount: Int { contextParameters.count + (receiver == nil ? 0 : 1) }
    var composableParameters: Set<Int> {
        Set(parameters.indices.filter { parameters[$0].callbackShape?.usesComposableABI == true })
    }
    var hasInlineContextCallback: Bool {
        isInline && parameters.contains {
            $0.callbackShape?.usesInlineContextABI == true && !$0.isCrossinline && !$0.isNoinline
        }
    }
}

struct JVMKotlinClassProperty {
    let name: String
    let hasExtensionReceiver: Bool
    let getterName: String
    let getterDescriptor: String
    let hasGetterSignature: Bool
    let annotationsMethodName: String?
    let annotationsMethodDescriptor: String?
    let fieldName: String?
    let fieldDescriptor: String?
    let isNullable: Bool
    let isVar: Bool
    let setterName: String?
    let setterDescriptor: String?
    let isSourceVisible: Bool
    let isProtected: Bool
    let sourceType: String?
    let isMovedFromInterfaceCompanion: Bool
}

struct JVMKotlinFieldProperty {
    let name: String
    let isVar: Bool
    let isSourceVisible: Bool
    let isProtected: Bool
    let sourceType: String?
}

struct JVMKotlinTopLevelProperty {
    let name: String
    var typeParameters: [JVMKotlinFunction.TypeParameter] = []
    let receiver: String?
    let result: String
    let getterName: String
    let getterDescriptor: String
}

struct JVMKotlinValueConstructor {
    let descriptor: String
    let parameters: [JVMKotlinFunction.Parameter]
    let visibility: String
}

struct JVMKotlinMetadataPayload {
    var kind: Int32 = 1
    var version: [Int32] = []
    var data1: [String] = [] {
        didSet { decodedPayload = nil }
    }
    var data2: [String] = []
    private var decodedPayload: (limit: Int, bytes: [UInt8]?)?

    var isFileFacade: Bool? {
        switch kind {
        case 1: false
        case 2, 4, 5: true
        default: nil
        }
    }

    struct FunctionTable {
        fileprivate let names: JVMMetadataNames
        fileprivate let types: TypeTable
        fileprivate let functions: [ProtoFields]
        fileprivate let ownerTypeParameters: [Int32: String]
    }

    var multifileParts: [String] { kind == 4 ? data1 : [] }
    var isMultifilePart: Bool { kind == 5 }


    func functionTable(byteLimit: Int) throws -> FunctionTable? {
        guard kind != 4, let isFileFacade, let major = version.first, (1...2).contains(major) else { return nil }
        let bytes = try decodedData(limit: byteLimit)
        var cursor = ProtoCursor(bytes[...])
        guard let tableLength = Int(exactly: try cursor.readVarint()) else { throw JVMClassReader.Invalid() }
        let names = try JVMMetadataNames(ProtoFields(cursor.readBytes(tableLength)), strings: data2)
        let declaration = try ProtoFields(bytes[cursor.position...])
        let classTypes = try TypeTable(declaration.message(30))
        var ownerTypeParameters: [Int32: String] = [:]
        if !isFileFacade {
            for parameter in try declaration.messages(5) {
                guard let id = parameter.int32(1), let name = try names.resolve(parameter.int32(2)),
                      JVMPortableIdentifier.accepts(name) else { continue }
                ownerTypeParameters[id] = name
            }
        }
        return FunctionTable(names: names, types: classTypes,
                             functions: try declaration.messages(isFileFacade ? 3 : 9),
                             ownerTypeParameters: ownerTypeParameters)
    }

    func sealedSubclasses(byteLimit: Int) throws -> [String] {
        guard kind == 1, let major = version.first, (1...2).contains(major) else { return [] }
        let (declaration, names) = try declarationData(byteLimit: byteLimit)
        // Class flags store modality in bits 4–5.
        guard (declaration.int32(1) ?? 0) & (3 << 4) == (3 << 4) else { return [] }
        let children = try declaration.int32List(16)
        let resolved = try children.compactMap { try names.resolve($0)?.replacingOccurrences(of: ".", with: "$") }
        return resolved.count == children.count ? resolved : []
    }

    func isObject(byteLimit: Int) throws -> Bool {
        guard kind == 1, let major = version.first, (1...2).contains(major) else { return false }
        let (declaration, _) = try declarationData(byteLimit: byteLimit)
        return (declaration.int32(1) ?? 0) & (7 << 6) == (5 << 6)
    }

    private func directSupertypes(byteLimit: Int) throws
        -> (names: JVMMetadataNames, types: TypeTable, supertypes: [(type: ProtoFields, nullable: Bool)])?
    {
        guard kind == 1, let major = version.first, (1...2).contains(major) else { return nil }
        let (declaration, names) = try declarationData(byteLimit: byteLimit)
        var types = try TypeTable(declaration.message(30))
        types.parameterNames = try Self.classTypeParameters(declaration, names: names)
        let inline = try declaration.messages(6).map { (type: $0, nullable: $0.bool(3) == true) }
        let indexed = try declaration.int32List(2).compactMap { types.resolve(index: $0) }
        return (names, types, inline + indexed)
    }

    func readOnlyCollectionSupertypes(byteLimit: Int) throws -> [String: String] {
        guard let (names, types, supertypes) = try directSupertypes(byteLimit: byteLimit) else { return [:] }
        let collectionNames: Set<String> = ["Collection", "List", "Map", "Set"]
        var result: [String: String] = [:]
        for type in supertypes {
            guard let name = try names.resolve(type.type.int32(6)), name.hasPrefix("kotlin/collections/"),
                  let short = name.split(separator: "/").last.map(String.init), collectionNames.contains(short),
                  let carrier = JVMClasspathIndex.collectionNames[short],
                  let source = try Self.sourceType(type, types: types, names: names) else { continue }
            result[carrier] = source
        }
        return result
    }

    func parameterizedSupertypes(byteLimit: Int) throws -> [String: [String]] {
        guard let (names, types, supertypes) = try directSupertypes(byteLimit: byteLimit) else { return [:] }
        var result: [String: [String]] = [:]
        for type in supertypes where type.type.has(2) {
            guard let name = try names.resolve(type.type.int32(6)), !name.hasPrefix("kotlin/") else { continue }
            let arguments = try type.type.messages(2)
            let rendered = try arguments.compactMap { try Self.argumentSource($0, types: types, names: names, depth: 0) }
            if rendered.count == arguments.count { result[name.replacingOccurrences(of: ".", with: "$")] = rendered }
        }
        return result
    }

    /// All direct supertypes rendered as Kotlin source types, keyed by the
    /// metadata class name (slash-separated packages, dot-separated nesting).
    /// Unlike `parameterizedSupertypes` this keeps `kotlin.*` entries and
    /// non-parameterized types: classpath stubs need them to re-attach Kotlin
    /// hierarchy edges (e.g. `CoroutineDispatcher : AbstractCoroutineContextElement`)
    /// whose classes exist only as bundled-stdlib sources, not on the classpath.
    func kotlinSupertypes(byteLimit: Int) throws -> [String: String] {
        guard let (names, types, supertypes) = try directSupertypes(byteLimit: byteLimit) else { return [:] }
        var result: [String: String] = [:]
        for type in supertypes {
            guard let name = try names.resolve(type.type.int32(6)),
                  let source = try Self.sourceType(type, types: types, names: names) else { continue }
            result[name] = source
        }
        return result
    }

    func comparableSupertype(byteLimit: Int) throws -> String? {
        guard let (names, types, supertypes) = try directSupertypes(byteLimit: byteLimit) else { return nil }
        for type in supertypes where try names.resolve(type.type.int32(6)) == "kotlin/Comparable" {
            return try Self.sourceType(type, types: types, names: names)
        }
        return nil
    }

    private static func classTypeParameters(_ declaration: ProtoFields, names: JVMMetadataNames) throws -> [Int32: String] {
        var parameters: [Int32: String] = [:]
        for parameter in try declaration.messages(5) {
            guard let id = parameter.int32(1), let name = try names.resolve(parameter.int32(2)),
                  JVMPortableIdentifier.accepts(name) else { continue }
            parameters[id] = name
        }
        return parameters
    }

    func classTypeParameterVariance(byteLimit: Int) throws -> [String: String] {
        guard kind == 1, let major = version.first, (1...2).contains(major) else { return [:] }
        let (declaration, names) = try declarationData(byteLimit: byteLimit)
        var result: [String: String] = [:]
        for parameter in try declaration.messages(5) {
            guard let name = try names.resolve(parameter.int32(2)), JVMPortableIdentifier.accepts(name) else { continue }
            switch parameter.int32(4) {
            case 0: result[name] = "in "
            case 1: result[name] = "out "
            default: continue
            }
        }
        return result
    }

    func suspendFunctions(in table: FunctionTable) throws -> [String: JVMKotlinSuspendFunction] {
        let names = table.names
        var classTypes = table.types
        if isFileFacade != true {
            classTypes.parameterNames = table.ownerTypeParameters
        }
        var result: [String: JVMKotlinSuspendFunction] = [:]
        for function in table.functions {
            guard (function.int32(9) ?? 0) & (1 << 13) != 0,
                  let name = try names.resolve(function.int32(2)),
                  let signature = try function.message(100),
                  let descriptor = try names.resolve(signature.int32(2)) else { continue }
            let jvmName = try names.resolve(signature.int32(1)) ?? name
            let carriers = (try? JVMDescriptor.parse(descriptor).0) ?? []
            var types = try function.message(30).map(TypeTable.init) ?? classTypes
            // Suspend signatures can reference the owner's or the function's
            // own type parameters (e.g. `suspend CoroutineScope.() -> T`).
            // Without their names the source-type renderer cannot spell them,
            // and the stub falls back to the erased kotlin.jvm.functions
            // carrier, which has no Kotlin declaration (KUU-4612).
            types.parameterNames = table.ownerTypeParameters.isEmpty ? classTypes.parameterNames : table.ownerTypeParameters
            let typeParameterMessages = try function.messages(4)
            guard let typeParameters = try Self.sourceTypeParameters(
                typeParameterMessages, types: &types, names: names
            ) else { continue }
            guard let returnType = try types.resolve(function, inline: 3, indexed: 7) else { continue }
            let carrier: JVMValueType
            if let concrete = try Self.resultType(returnType, types: types, names: names) {
                carrier = concrete
            } else if typeParameterMessages.contains(where: { parameter in
                returnType.type.int32(7).map { $0 == parameter.int32(1) } == true
                    || returnType.type.int32(9).map { $0 == parameter.int32(2) } == true
            }) {
                carrier = .reference("java/lang/Object", nullable: true)
            } else {
                continue
            }
            let receiver = try types.resolve(function, inline: 5, indexed: 8)
            let parameters = try function.messages(6).enumerated().map { index, parameter in
                let resolved = try types.resolve(parameter, inline: 3, indexed: 5)
                let sourceType = try resolved.flatMap { type in
                    let physicalIndex = index + (receiver == nil ? 0 : 1)
                    let differsFromCarrier: Bool
                    if jvmName.contains("-"), carriers.indices.contains(physicalIndex),
                       let logical = try Self.resultType(type, types: types, names: names) {
                        differsFromCarrier = logical.descriptor != carriers[physicalIndex].descriptor
                    } else {
                        differsFromCarrier = false
                    }
                    // Bare type-parameter parameters (e.g. `value: T`) carry
                    // no class name; render them so they do not degrade to
                    // the erased kotlin.Any carrier.
                    let isBareTypeParameter = (try? names.resolve(type.type.int32(6))) == nil
                    return type.type.has(2) || type.type.has(7) || type.type.has(9) || differsFromCarrier || isBareTypeParameter
                        ? try Self.sourceType(type, types: types, names: names) : nil
                }
                return JVMKotlinSuspendFunction.Parameter(
                    name: try names.resolve(parameter.int32(2)),
                    isNullable: resolved?.nullable ?? false,
                    sourceType: sourceType
                )
            }
            // Bare type-parameter results (e.g. `suspend CoroutineScope.() -> T`)
            // carry no type arguments; render them too so callers keep `T`
            // instead of degrading to kotlin.Any?.
            let resultIsTypeParameter = (try? names.resolve(returnType.type.int32(6))) == nil
            let info = JVMKotlinSuspendFunction(
                name: name, result: carrier,
                sourceResult: returnType.type.has(2) || resultIsTypeParameter
                    ? try Self.sourceType(returnType, types: types, names: names) : nil,
                parameters: parameters, receiverIsNullable: receiver?.nullable,
                typeParameters: typeParameters
            )
            guard result.updateValue(info, forKey: jvmName + descriptor) == nil else { throw JVMClassReader.Invalid() }
        }
        return result
    }

    func annotationVarargElements(byteLimit: Int) throws -> Set<String> {
        guard kind == 1, let major = version.first, (1...2).contains(major) else { return [] }
        let bytes = try decodedData(limit: byteLimit)
        var cursor = ProtoCursor(bytes[...])
        guard let tableLength = Int(exactly: try cursor.readVarint()) else { throw JVMClassReader.Invalid() }
        let names = try JVMMetadataNames(ProtoFields(cursor.readBytes(tableLength)), strings: data2)
        let declaration = try ProtoFields(bytes[cursor.position...])
        var result = Set<String>()
        for constructor in try declaration.messages(8) {
            for parameter in try constructor.messages(2) where parameter.has(4) || parameter.has(6) {
                if let name = try names.resolve(parameter.int32(2)) { result.insert(name) }
            }
        }
        return result
    }

    func classPropertyCandidates(byteLimit: Int) throws -> [JVMKotlinClassProperty] {
        guard kind == 1, let major = version.first, (1...2).contains(major) else { return [] }
        let (declaration, names) = try declarationData(byteLimit: byteLimit)
        var types = try TypeTable(declaration.message(30))
        types.parameterNames = try Self.classTypeParameters(declaration, names: names)
        return try declaration.messages(10).compactMap { property in
            guard let name = try names.resolve(property.int32(2)), JVMPortableIdentifier.accepts(name),
                  let type = try types.resolve(property, inline: 3, indexed: 9),
                  let signature = try property.message(100)
            else { return nil }
            let field = try signature.message(1)
            let fieldName = try names.resolve(field?.int32(1)) ?? (field != nil ? name : nil)
            let encodedFieldDescriptor = try names.resolve(field?.int32(2))
            let metadataFieldType = try Self.resultType(type, types: types, names: names)
            let fieldDescriptor = encodedFieldDescriptor ?? (field != nil ? metadataFieldType?.descriptor : nil)
            let getterName: String
            let descriptor: String
            let hasGetterSignature: Bool
            if let getter = try signature.message(3),
               let encodedName = try names.resolve(getter.int32(1)),
               let encodedDescriptor = try names.resolve(getter.int32(2)) {
                getterName = encodedName
                descriptor = encodedDescriptor
                hasGetterSignature = true
            } else {
                guard let fieldDescriptor else { return nil }
                getterName = "get" + String(name.prefix(1)).uppercased() + name.dropFirst()
                descriptor = "()" + fieldDescriptor
                hasGetterSignature = false
            }
            let setter = try signature.message(4)
            let setterName = try names.resolve(setter?.int32(1))
            let setterDescriptor = try names.resolve(setter?.int32(2))
            let annotationsMethod = try signature.message(2)
            let annotationsMethodName = try names.resolve(annotationsMethod?.int32(1))
            let encodedAnnotationsMethodDescriptor = try names.resolve(annotationsMethod?.int32(2))
            let annotationsMethodDescriptor: String?
            if let encodedAnnotationsMethodDescriptor {
                annotationsMethodDescriptor = encodedAnnotationsMethodDescriptor
            } else if annotationsMethodName != nil, let closingParenthesis = descriptor.firstIndex(of: ")") {
                annotationsMethodDescriptor = String(descriptor[...closingParenthesis]) + "V"
            } else {
                annotationsMethodDescriptor = nil
            }
            let flags = property.int32(11) ?? 6
            let visibility = (flags >> 1) & 7
            let sourceType = try Self.sourceType(type, types: types, names: names)
            return JVMKotlinClassProperty(name: name, hasExtensionReceiver: property.has(5) || property.has(10),
                                           getterName: getterName, getterDescriptor: descriptor,
                                           hasGetterSignature: hasGetterSignature,
                                           annotationsMethodName: annotationsMethodName,
                                           annotationsMethodDescriptor: annotationsMethodDescriptor,
                                           fieldName: fieldName, fieldDescriptor: fieldDescriptor,
                                           isNullable: type.nullable, isVar: flags & (1 << 8) != 0 || setter != nil,
                                           setterName: setterName, setterDescriptor: setterDescriptor,
                                           isSourceVisible: visibility == 2 || visibility == 3,
                                           isProtected: visibility == 2,
                                           sourceType: sourceType,
                                           isMovedFromInterfaceCompanion: property.int32(101) == 1)
        }
    }

    func classFieldPropertyCandidates(byteLimit: Int) throws -> [JVMKotlinFieldProperty] {
        guard kind == 1, let major = version.first, (1...2).contains(major) else { return [] }
        let (declaration, names) = try declarationData(byteLimit: byteLimit)
        var types = try TypeTable(declaration.message(30))
        types.parameterNames = try Self.classTypeParameters(declaration, names: names)
        return try declaration.messages(10).compactMap { property in
            guard let name = try names.resolve(property.int32(2)), JVMPortableIdentifier.accepts(name),
                  let type = try types.resolve(property, inline: 3, indexed: 9) else { return nil }
            let signature = try property.message(100)
            guard try signature?.message(3) == nil else { return nil }
            let setter = try signature?.message(4)
            let flags = property.int32(11) ?? 6
            let visibility = (flags >> 1) & 7
            return JVMKotlinFieldProperty(name: name,
                                          isVar: flags & (1 << 8) != 0 || setter != nil,
                                          isSourceVisible: visibility == 2 || visibility == 3,
                                          isProtected: visibility == 2,
                                          sourceType: try Self.sourceType(type, types: types, names: names))
        }
    }

    private func declarationData(byteLimit: Int) throws -> (ProtoFields, JVMMetadataNames) {
        let bytes = try decodedData(limit: byteLimit)
        var cursor = ProtoCursor(bytes[...])
        guard let tableLength = Int(exactly: try cursor.readVarint()) else { throw JVMClassReader.Invalid() }
        let names = try JVMMetadataNames(ProtoFields(cursor.readBytes(tableLength)), strings: data2)
        return (try ProtoFields(bytes[cursor.position...]), names)
    }

    private static let memberSignatureBinding = JVMMetadataMemberSignatureScalar(resolve: LeanParser.resolveFeatureSymbol)

    func collidingMemberSourceNames(byteLimit: Int) throws -> [String: String] {
        guard kind == 1, let major = version.first, (1...2).contains(major) else { return [:] }
        let (declaration, names) = try declarationData(byteLimit: byteLimit)
        let ownerTypes = try TypeTable(declaration.message(30))
        var sourceNames: [String: String] = [:]
        for function in try declaration.messages(9) {
            let input = JVMMetadataMemberSignatureInput(
                flags: UInt32(bitPattern: function.int32(9) ?? 6),
                hasReceiver: function.has(5) || function.has(8)
            )
            guard let result = Self.memberSignatureBinding?.call(input) else {
                throw JVMFrontendError(message: "Unable to run the bundled Lean JVM metadata member signature policy.")
            }
            let eligibility = result.eligibility
            guard eligibility != .hidden,
                  let name = try names.resolve(function.int32(2)), JVMPortableIdentifier.accepts(name) else { continue }
            let signature = try function.message(100)
            let jvmName = try names.resolve(signature?.int32(1)) ?? name
            if let descriptor = try names.resolve(signature?.int32(2)) {
                sourceNames[jvmName + descriptor] = name
                continue
            }
            // A malformed type table or parameter message is reported even when inference is ineligible.
            let types = try function.message(30).map(TypeTable.init) ?? ownerTypes
            let parameters = try function.messages(6)
            guard eligibility == .explicitOrInferred,
                  let type = try types.resolve(function, inline: 3, indexed: 7),
                  let result = try Self.resultType(type, types: types, names: names) else { continue }
            let carriers = try parameters.compactMap { parameter in
                try types.resolve(parameter, inline: 3, indexed: 5).flatMap {
                    try Self.resultType($0, types: types, names: names)
                }
            }
            guard carriers.count == parameters.count else { continue }
            let descriptor = "(" + carriers.map(\.descriptor).joined() + ")" + result.descriptor
            sourceNames[jvmName + descriptor] = name
        }
        for property in try classPropertyCandidates(byteLimit: byteLimit) where property.isSourceVisible {
            sourceNames[property.getterName + property.getterDescriptor] = property.getterName
        }
        return sourceNames
    }

    func constructorParameterNames(byteLimit: Int) throws -> [String: (names: [String], sourceTypes: [String]?)] {
        guard kind == 1, let major = version.first, (1...2).contains(major) else { return [:] }
        let (declaration, names) = try declarationData(byteLimit: byteLimit)
        var types = try TypeTable(declaration.message(30))
        types.parameterNames = try Self.classTypeParameters(declaration, names: names)
        var result: [String: (names: [String], sourceTypes: [String]?)] = [:]
        for constructor in try declaration.messages(8) {
            let flags = constructor.int32(1) ?? 6
            guard (flags >> 1) & 7 == 3 || (flags >> 1) & 7 == 2 else { continue }
            let parameters = try constructor.messages(2)
            guard !parameters.isEmpty else { continue }
            let labels = try parameters.compactMap { try names.resolve($0.int32(2)) }
            guard labels.count == parameters.count, Set(labels).count == labels.count,
                  labels.allSatisfy(JVMPortableIdentifier.accepts) else { continue }
            let rendered = try parameters.map { parameter -> String? in
                let isVararg = parameter.has(4) || parameter.has(6)
                return try types.resolve(parameter, inline: isVararg ? 4 : 3, indexed: isVararg ? 6 : 5).flatMap {
                    try Self.sourceType($0, types: types, names: names)
                }
            }
            let isSource = { (type: String?) in
                type.map { !$0.contains("(*") && !$0.contains("*)") && !$0.contains(", *,") } ?? false
            }
            let sourceTypes = rendered.allSatisfy(isSource) ? rendered.compactMap { $0 } : nil
            let signature = try constructor.message(100)
            if let descriptor = try names.resolve(signature?.int32(2)) {
                result[descriptor] = (labels, sourceTypes)
                continue
            }
            let carriers = try parameters.compactMap { parameter in
                try types.resolve(parameter, inline: 3, indexed: 5).flatMap {
                    try Self.resultType($0, types: types, names: names)
                }
            }
            guard carriers.count == parameters.count else { continue }
            let descriptor = "(" + carriers.map(\.descriptor).joined() + ")V"
            result[descriptor] = (labels, sourceTypes)
        }
        return result
    }

    func constructorsWithLoweredParameters(byteLimit: Int) throws -> [JVMKotlinValueConstructor] {
        guard kind == 1, let major = version.first, (1...2).contains(major) else { return [] }
        let (declaration, names) = try declarationData(byteLimit: byteLimit)
        let types = try TypeTable(declaration.message(30))
        var result: [JVMKotlinValueConstructor] = []
        for constructor in try declaration.messages(8) {
            guard let visibility = try LeanParser.loweredConstructorVisibility(flags: constructor.int32(1) ?? 6)
            else { continue }
            let fields = try constructor.messages(2)
            guard !fields.isEmpty else { continue }
            let signature = try constructor.message(100)
            let bridgeDescriptor: String
            let resolvedParameterCount: Int
            if let explicitDescriptor = try names.resolve(signature?.int32(2)) {
                bridgeDescriptor = explicitDescriptor
                resolvedParameterCount = fields.count
            } else {
                let carriers = try fields.compactMap { parameter in
                    try types.resolve(parameter, inline: 3, indexed: 5).flatMap {
                        try Self.resultType($0, types: types, names: names)
                    }
                }
                bridgeDescriptor = "(" + carriers.map(\.descriptor).joined() + ")V"
                resolvedParameterCount = carriers.count
            }
            guard let plan = try LeanParser.loweredConstructorPlan(
                descriptor: bridgeDescriptor,
                parameterFlags: fields.map { UInt8(truncatingIfNeeded: $0.int32(1) ?? 0) },
                resolvedParameterCount: resolvedParameterCount
            ) else { continue }
            let parameters = try zip(fields, plan.defaults).compactMap { parameter, hasDefaultValue
                -> JVMKotlinFunction.Parameter? in
                guard !parameter.has(4), !parameter.has(6),
                      let name = try names.resolve(parameter.int32(2)), JVMPortableIdentifier.accepts(name),
                      let type = try types.resolve(parameter, inline: 3, indexed: 5),
                      let rendered = try Self.renderSourceType(type, types: types, names: names) else { return nil }
                return .init(name: name, sourceType: rendered.text, isVararg: false, hasDefaultValue: hasDefaultValue,
                             callbackShape: rendered.callbackShape, containsFunctionType: rendered.containsFunctionType)
            }
            guard fields.count == parameters.count else { continue }
            result.append(.init(descriptor: plan.descriptor, parameters: parameters, visibility: visibility))
        }
        return result
    }

    func valueClassConstructors(byteLimit: Int) throws -> [JVMKotlinValueConstructor] {
        guard kind == 1, let major = version.first, (1...2).contains(major) else { return [] }
        let (declaration, names) = try declarationData(byteLimit: byteLimit)
        let types = try TypeTable(declaration.message(30))
        return try declaration.messages(8).compactMap { constructor in
            let visibility = ((constructor.int32(1) ?? 6) >> 1) & 7
            guard visibility == 3, let signature = try constructor.message(100),
                  try names.resolve(signature.int32(1)) == "constructor-impl",
                  let descriptor = try names.resolve(signature.int32(2)) else { return nil }
            let fields = try constructor.messages(2)
            let parameters = try fields.compactMap { parameter -> JVMKotlinFunction.Parameter? in
                guard !parameter.has(4), !parameter.has(6),
                      let name = try names.resolve(parameter.int32(2)), JVMPortableIdentifier.accepts(name),
                      let type = try types.resolve(parameter, inline: 3, indexed: 5),
                      let rendered = try Self.renderSourceType(type, types: types, names: names) else { return nil }
                return .init(name: name, sourceType: rendered.text, isVararg: false, hasDefaultValue: false,
                             callbackShape: rendered.callbackShape, containsFunctionType: rendered.containsFunctionType)
            }
            guard !fields.isEmpty, fields.count == parameters.count else { return nil }
            return .init(descriptor: descriptor, parameters: parameters, visibility: "")
        }
    }

    func topLevelConstants(byteLimit: Int) throws -> [String: String] {
        guard kind == 2 || kind == 5, let major = version.first, (1...2).contains(major) else { return [:] }
        let (declaration, names) = try declarationData(byteLimit: byteLimit)
        var constants: [String: String] = [:]
        for property in try declaration.messages(4) {
            let flags = property.int32(11) ?? 6
            guard flags & (1 << 9) != 0, (flags >> 1) & 7 == 3,
                  let name = try names.resolve(property.int32(2)), JVMPortableIdentifier.accepts(name),
                  let signature = try property.message(100), let field = try signature.message(1) else { continue }
            constants[try names.resolve(field.int32(1)) ?? name] = name
        }
        return constants
    }

    func topLevelProperties(byteLimit: Int) throws -> [JVMKotlinTopLevelProperty] {
        guard kind == 2 || kind == 5, let major = version.first, (1...2).contains(major) else { return [] }
        let (declaration, names) = try declarationData(byteLimit: byteLimit)
        let packageTypes = try TypeTable(declaration.message(30))
        return try declaration.messages(4).compactMap { property in
            var types = packageTypes
            guard let typeParameters = try Self.sourceTypeParameters(
                property.messages(4), types: &types, names: names
            ) else { return nil }
            let receiver = try types.resolve(property, inline: 5, indexed: 10)
            let receiverType = try receiver.flatMap { try Self.renderSourceType($0, types: types, names: names) }
            guard let name = try names.resolve(property.int32(2)), JVMPortableIdentifier.accepts(name),
                  receiver == nil || receiverType != nil, receiverType?.containsFunctionType != true,
                  let result = try types.resolve(property, inline: 3, indexed: 9),
                  let resultType = try Self.sourceType(result, types: types, names: names),
                  let signature = try property.message(100),
                  let getter = try signature.message(3),
                  let getterName = try names.resolve(getter.int32(1)),
                  let descriptor = try names.resolve(getter.int32(2))
            else { return nil }
            return JVMKotlinTopLevelProperty(name: name, typeParameters: typeParameters,
                                              receiver: receiverType?.text, result: resultType,
                                              getterName: getterName, getterDescriptor: descriptor)
        }
    }

    private static func sourceTypeParameters(
        _ parameters: [ProtoFields], types: inout TypeTable, names: JVMMetadataNames
    ) throws -> [JVMKotlinFunction.TypeParameter]? {
        let ids = try parameters.compactMap { parameter -> Int32? in
            guard parameter.bool(3) != true, let id = parameter.int32(1),
                  let name = try names.resolve(parameter.int32(2)), JVMPortableIdentifier.accepts(name)
            else { return nil }
            types.parameterNames[id] = name
            return id
        }
        // Register every name before resolving bounds: a bound can
        // reference a later type parameter (e.g. `<T : Comparable<R>, R>`).
        guard ids.count == parameters.count else { return nil }
        var result: [JVMKotlinFunction.TypeParameter] = []
        for (id, parameter) in zip(ids, parameters) {
            let inlineBounds = try parameter.messages(5).map { (type: $0, nullable: $0.bool(3) == true) }
            let boundIDs = try parameter.int32List(6)
            let indexedBounds = boundIDs.compactMap { types.resolve(index: $0) }
            let allBounds = inlineBounds + indexedBounds
            let bounds = try allBounds.compactMap { try sourceType($0, types: types, names: names) }
            guard indexedBounds.count == boundIDs.count, bounds.count == allBounds.count,
                  let name = types.parameterNames[id] else { return nil }
            result.append(.init(name: name, bounds: bounds))
        }
        return result
    }


    fileprivate struct TypeTable {
        let entries: [ProtoFields]
        let firstNullable: Int
        var parameterNames: [Int32: String] = [:]

        init(_ message: ProtoFields?) throws {
            entries = try message?.messages(1) ?? []
            firstNullable = Int(message?.int32(2) ?? -1)
        }

        func resolve(_ message: ProtoFields, inline: Int, indexed: Int) throws -> (type: ProtoFields, nullable: Bool)? {
            if let type = try message.message(inline) { return (type, type.bool(3) == true) }
            return message.int32(indexed).flatMap { resolve(index: $0) }
        }

        func resolve(index: Int32) -> (type: ProtoFields, nullable: Bool)? {
            guard entries.indices.contains(Int(index)) else { return nil }
            let type = entries[Int(index)]
            return (type, type.bool(3) == true || (firstNullable >= 0 && index >= firstNullable))
        }
    }

    private static func resultType(
        _ resolved: (type: ProtoFields, nullable: Bool), types: TypeTable, names: JVMMetadataNames, depth: Int = 0
    ) throws -> JVMValueType? {
        let (type, nullable) = resolved
        guard let name = try names.resolve(type.int32(6)) else {
            return type.has(7) || type.has(9) ? .reference("java/lang/Object", nullable: true) : nil
        }
        switch name {
        case "kotlin/Any": return .reference("java/lang/Object", nullable: nullable)
        case "kotlin/String": return nullable ? .reference("java/lang/String", nullable: true) : .string
        case "kotlin/Unit": return nullable ? .reference(name, nullable: true) : .unit
        case "kotlin/Nothing": return .reference(name, nullable: nullable)
        case "kotlin/Array":
            guard depth < 255 else { return nil }
            let object = JVMValueType.reference("java/lang/Object", nullable: true)
            let element: JVMValueType
            if let argument = try type.message(2), argument.int32(1) != 0,
               let component = try types.resolve(argument, inline: 2, indexed: 3) {
                guard let carrier = try resultType(component, types: types, names: names, depth: depth + 1) else { return nil }
                element = carrier == .unit ? .reference("kotlin/Unit", nullable: false) : JVMClasspathIndex.boxed(carrier)
            } else {
                element = object
            }
            return .reference("[" + element.descriptor, nullable: nullable)
        default:
            if name.hasPrefix("kotlin/") {
                let short = String(name.dropFirst("kotlin/".count))
                if let primitive = PrimitiveType(rawValue: short.lowercased()), primitive.kotlinName == short {
                    let carrier = JVMValueType.primitive(primitive)
                    return nullable ? .reference(carrier.boxName!, nullable: true) : carrier
                }
                if let element = JVMClasspathIndex.primitiveArrays[short] {
                    return .reference("[" + element.descriptor, nullable: nullable)
                }
            }
            if let arity = functionArity(name) {
                let suspend = name.hasPrefix("kotlin/SuspendFunction")
                let physicalArity = arity + (suspend ? 1 : 0)
                let interfaceArity = physicalArity > 22 ? "N" : String(physicalArity)
                return .reference("kotlin/jvm/functions/Function" + interfaceArity, nullable: nullable)
            }
            let binaryName = name.replacingOccurrences(of: ".", with: "$")
            let carrier = JVMClasspathIndex.builtinName(binaryName) ?? binaryName
            guard (try? JVMDescriptor.parse("()L" + carrier + ";")) != nil else { return nil }
            return .reference(carrier, nullable: nullable)
        }
    }

    func functions(in table: FunctionTable, isValueClass: Bool = false, hasReadOnlyListSupertype: Bool = false, functionTypeMemberNames: Set<String> = [], metroFactory: Bool = false, defaultMethodNames: Set<String> = [], composableMemberNames: Set<String> = [], ownerIsInterface: Bool = false, ownerIsSAM: Bool = false) throws -> [JVMKotlinFunction] {
        let names = table.names
        let classTypes = table.types
        let ownerTypeParameters = table.ownerTypeParameters
        var result: [JVMKotlinFunction] = []
        for function in table.functions {
            guard let name = try names.resolve(function.int32(2)) else { continue }
            let flags = function.int32(9) ?? 0
            let isInfix = flags & (1 << 9) != 0
            let isOperator = flags & (1 << 8) != 0
            let isSubList = hasReadOnlyListSupertype && name == "subList"
            let signature = try function.message(100)
            let jvmName: String?
            var descriptor: String?
            if let signature {
                jvmName = try names.resolve(signature.int32(1))
                descriptor = try names.resolve(signature.int32(2))
            } else {
                jvmName = nil
                descriptor = nil
            }
            var types = try function.message(30).map(TypeTable.init) ?? classTypes
            let isFinal = (flags >> 4) & 3 == 0
            if isInfix || isSubList || isFinal || functionTypeMemberNames.contains(jvmName ?? name) {
                types.parameterNames = ownerTypeParameters
            }
            let typeParameterMessages = try function.messages(4)
            guard typeParameterMessages.isEmpty || isFileFacade == true
                || functionTypeMemberNames.contains(jvmName ?? name) else { continue }
            guard let typeParameters = try Self.sourceTypeParameters(
                typeParameterMessages, types: &types, names: names
            ) else { continue }
            guard let returnResolved = try types.resolve(function, inline: 3, indexed: 7),
                  let renderedResult = try Self.renderSourceType(returnResolved, types: types, names: names) else { continue }
            let resultType = renderedResult.text
            let receiver = try types.resolve(function, inline: 5, indexed: 8)
            let renderedReceiver = try receiver.flatMap { try Self.renderSourceType($0, types: types, names: names) }
            let receiverType = renderedReceiver?.text
            guard receiver == nil || renderedReceiver != nil else { continue }
            let contextMessages = try function.messages(13)
            let contextTypes = try contextMessages.compactMap { try types.resolve($0, inline: 3, indexed: 5) }
            let contextParameters = try zip(contextMessages, contextTypes).compactMap { parameter, resolved -> JVMKotlinFunction.Parameter? in
                guard let rendered = try Self.renderSourceType(resolved, types: types, names: names) else { return nil }
                return .init(name: try names.resolve(parameter.int32(2)), sourceType: rendered.text,
                             isVararg: false, hasDefaultValue: false, callbackShape: rendered.callbackShape, containsFunctionType: rendered.containsFunctionType)
            }
            guard contextParameters.count == contextMessages.count else { continue }
            let parameterMessages = try function.messages(6)
            let hasMemberDefaults = isFileFacade != true && defaultMethodNames.contains(jvmName ?? name)
                && parameterMessages.contains { ($0.int32(1) ?? 0) & 2 != 0 }
            let isGenericFinalGetter = isFileFacade != true && isFinal && !name.hasPrefix("get")
                && returnResolved.type.has(2) && parameterMessages.isEmpty
            let hasStableMemberParameters = isFileFacade != true && (isFinal || metroFactory || ownerIsInterface)
                && receiver == nil && contextParameters.isEmpty
                && !parameterMessages.isEmpty && flags & (1 << 15) == 0
                && parameterMessages.allSatisfy { ($0.int32(1) ?? 0) & 2 == 0 }
            var parameters: [JVMKotlinFunction.Parameter] = []
            var hasFunctionTypes = renderedResult.containsFunctionType || (renderedReceiver?.containsFunctionType ?? false)
            var valid = true
            for parameter in parameterMessages {
                let parameterName = try names.resolve(parameter.int32(2))
                let flags = parameter.int32(1) ?? 0
                let hasDefaultValue = flags & 2 != 0
                if let vararg = try types.resolve(parameter, inline: 4, indexed: 6) {
                    guard let element = try Self.renderSourceType(vararg, types: types, names: names) else {
                        valid = false
                        break
                    }
                    parameters.append(JVMKotlinFunction.Parameter(name: parameterName, sourceType: element.text,
                        isVararg: true, hasDefaultValue: hasDefaultValue, callbackShape: element.callbackShape, containsFunctionType: element.containsFunctionType))
                    hasFunctionTypes = hasFunctionTypes || element.containsFunctionType
                    continue
                }
                guard let resolved = try types.resolve(parameter, inline: 3, indexed: 5),
                      let rendered = try Self.renderSourceType(resolved, types: types, names: names) else {
                    valid = false
                    break
                }
                parameters.append(JVMKotlinFunction.Parameter(name: parameterName, sourceType: rendered.text, isVararg: false,
                    hasDefaultValue: hasDefaultValue, isCrossinline: flags & 4 != 0, isNoinline: flags & 8 != 0,
                    callbackShape: rendered.callbackShape, containsFunctionType: rendered.containsFunctionType))
                hasFunctionTypes = hasFunctionTypes || rendered.containsFunctionType
            }
            let isSuspend = flags & (1 << 13) != 0
            let isValueOperator = isValueClass && isOperator && receiver == nil && contextParameters.isEmpty
                && JVMKotlinFunction.valueOperators.contains(name) && descriptor != nil
            let isValueMember = isValueClass && !isSuspend && !isOperator && receiver == nil && contextParameters.isEmpty
                && jvmName?.hasPrefix(name + "-") == true && descriptor != nil
            let isMangledMember = isFileFacade != true && receiver == nil && contextParameters.isEmpty
                && jvmName?.hasPrefix(name + "-") == true && descriptor != nil && !isValueClass
            let mangledExtensionReceiverDescriptor: String? = if isFileFacade != true, contextParameters.isEmpty,
                jvmName?.hasPrefix(name + "-") == true, let receiver {
                try Self.resultType(receiver, types: types, names: names)?.descriptor
            } else {
                nil
            }
            let hasStableParameters = hasStableMemberParameters && !isMangledMember
                && (metroFactory || ownerIsSAM || parameters.allSatisfy { parameter in
                    parameter.sourceType == "kotlin.String"
                        || ["kotlin.Boolean", "kotlin.Byte", "kotlin.Short", "kotlin.Int", "kotlin.Long",
                            "kotlin.Char", "kotlin.Float", "kotlin.Double"].contains(parameter.sourceType)
                })
            guard valid, composableMemberNames.contains(jvmName ?? name)
                || functionTypeMemberNames.contains(jvmName ?? name) && resultType.hasPrefix("kotlinx.coroutines.flow.Flow<")
                || hasFunctionTypes || (isFileFacade == true) || receiver != nil || isInfix || isOperator || isValueOperator || isValueMember || isSubList
                || isGenericFinalGetter || isMangledMember || hasStableParameters || hasMemberDefaults else { continue }
            var logicalParameterDescriptors: [String]?
            if isValueOperator || isValueMember || isMangledMember {
                let descriptors = try parameterMessages.compactMap { parameter in
                    try types.resolve(parameter, inline: 3, indexed: 5).flatMap {
                        try Self.resultType($0, types: types, names: names)?.descriptor
                    }
                }
                guard descriptors.count == parameters.count else { continue }
                logicalParameterDescriptors = descriptors
            }
            if descriptor == nil, !isSuspend {
                var inputs = contextTypes + [receiver].compactMap { $0 }
                for parameter in parameterMessages {
                    if let type = try types.resolve(parameter, inline: 3, indexed: 5) {
                        inputs.append(type)
                    }
                }
                let carriers = try inputs.compactMap {
                    try Self.resultType($0, types: types, names: names)
                }
                guard carriers.count == parameters.count + contextParameters.count + (receiver == nil ? 0 : 1),
                      let resultCarrier = try Self.resultType(returnResolved, types: types, names: names)
                else { continue }
                descriptor = "(" + carriers.map { $0 == .unit ? "Lkotlin/Unit;" : $0.descriptor }.joined() + ")" + resultCarrier.descriptor
            }
            result.append(JVMKotlinFunction(
                name: name,
                jvmName: jvmName,
                descriptor: descriptor,
                result: resultType,
                parameters: parameters,
                typeParameters: typeParameters,
                contextParameters: contextParameters,
                receiver: receiverType,
                isSuspend: isSuspend,
                isInline: flags & (1 << 10) != 0,
                isOperator: isOperator,
                isInfix: isInfix,
                valueOperatorParameterDescriptors: isValueOperator ? logicalParameterDescriptors : nil,
                valueMemberParameterDescriptors: isValueMember ? logicalParameterDescriptors : nil,
                mangledMemberParameterDescriptors: isMangledMember ? logicalParameterDescriptors : nil,
                mangledExtensionReceiverDescriptor: mangledExtensionReceiverDescriptor,
                isGenericFinalGetter: isGenericFinalGetter,
                hasStableFinalParameters: hasStableParameters,
                resultContainsFunctionType: renderedResult.containsFunctionType,
                receiverContainsFunctionType: renderedReceiver?.containsFunctionType ?? false
            ))
        }
        return result
    }

    private static func sourceType(
        _ resolved: (type: ProtoFields, nullable: Bool),
        types: TypeTable,
        names: JVMMetadataNames,
        depth: Int = 0
    ) throws -> String? {
        try renderSourceType(resolved, types: types, names: names, depth: depth)?.text
    }

    private struct RenderedSourceType {
        var text: String
        var callbackShape: JVMKotlinFunction.Parameter.CallbackShape? = nil
        var containsNestedFunctionType = false

        var containsFunctionType: Bool { callbackShape != nil || containsNestedFunctionType }
    }

    private static func renderSourceType(
        _ resolved: (type: ProtoFields, nullable: Bool),
        types: TypeTable,
        names: JVMMetadataNames,
        depth: Int = 0
    ) throws -> RenderedSourceType? {
        guard depth < 64 else { return nil }
        let (type, nullable) = resolved
        let suffix = nullable ? "?" : ""
        switch try names.resolve(type.int32(6)) {
        case "kotlin/Any": return .init(text: "kotlin.Any" + suffix)
        case "kotlin/String": return .init(text: "kotlin.String" + suffix)
        case "kotlin/Unit": return .init(text: "kotlin.Unit" + suffix)
        case "kotlin/Nothing": return .init(text: "kotlin.Nothing" + suffix)
        default: break
        }
        guard let name = try names.resolve(type.int32(6)) else {
            let id = type.int32(7)
            let name = try id.flatMap { types.parameterNames[$0] }
                ?? names.resolve(type.int32(9)).flatMap { value in
                    types.parameterNames.values.contains(value) ? value : nil
                }
            return name.map { .init(text: "`\($0)`" + suffix) }
        }
        if let arity = functionArity(name) {
            let arguments = try type.messages(2)
            guard arguments.count == arity + 1 else { return nil }
            var rendered: [String] = []
            for argument in arguments {
                guard let argumentType = try argumentSource(argument, types: types, names: names, depth: depth + 1) else { return nil }
                rendered.append(argumentType)
            }
            let isLoweredSuspendFunction = (type.int32(1) ?? 0) & 1 != 0
                && !name.hasPrefix("kotlin/SuspendFunction")
            let isSuspendFunction = isLoweredSuspendFunction || name.hasPrefix("kotlin/SuspendFunction")
            let isExtension = try hasTypeAnnotation("kotlin/ExtensionFunctionType", type: type, names: names)
            let isComposable = try hasTypeAnnotation(ComposePlugin.jvmComposableBinaryName, type: type, names: names)
            let returnType: String
            let inputs: [String]
            if isLoweredSuspendFunction {
                // Kotlin/JVM metadata can encode suspend function types as
                // FunctionN with a trailing Continuation<R> and Any? result.
                guard arity > 0, let continuation = try types.resolve(arguments[arity - 1], inline: 2, indexed: 3),
                      try names.resolve(continuation.type.int32(6)) == "kotlin/coroutines/Continuation",
                      let argument = try continuation.type.message(2),
                      let result = try types.resolve(argument, inline: 2, indexed: 3),
                      let sourceResult = try sourceType(result, types: types, names: names, depth: depth + 1)
                else { return nil }
                returnType = sourceResult
                inputs = Array(rendered.prefix(arity - 1))
            } else {
                returnType = rendered[arity]
                inputs = Array(rendered.dropLast())
            }
            let contextCount = try contextFunctionParameterCount(type, names: names)
            guard contextCount <= inputs.count else { return nil }
            let contextInputs = inputs.prefix(contextCount)
            let remaining = inputs.dropFirst(contextCount)
            let receiver: String?
            let parameters: [String]
            if isExtension {
                guard let extensionReceiver = remaining.first else { return nil }
                receiver = extensionReceiver
                parameters = Array(remaining.dropFirst())
            } else {
                receiver = nil
                parameters = Array(remaining)
            }
            let parameterList = parameters.joined(separator: ", ")
            let body: String
            if let receiver {
                body = receiver + ".(" + parameterList + ") -> " + returnType
            } else {
                body = "(" + parameterList + ") -> " + returnType
            }
            let context = contextInputs.isEmpty ? "" : "context(" + contextInputs.joined(separator: ", ") + ") "
            let functionType = ComposePlugin.jvmSourceAnnotationPrefix(composable: isComposable) + context
                + (isSuspendFunction ? "suspend " : "") + body
            return .init(text: nullable ? "(" + functionType + ")?" : functionType,
                         callbackShape: .init(isNullable: nullable, isComposable: isComposable,
                                              contextParameterCount: contextCount))
        }
        var base = sourceClassName(name)
        let arguments = try type.messages(2)
        var containsNestedFunctionType = false
        if !arguments.isEmpty {
            var rendered: [String] = []
            for argument in arguments {
                guard let argumentType = try renderArgumentSource(argument, types: types, names: names, depth: depth + 1) else { return nil }
                rendered.append(argumentType.text)
                containsNestedFunctionType = containsNestedFunctionType || argumentType.containsFunctionType
            }
            base += "<" + rendered.joined(separator: ", ") + ">"
        }
        return .init(text: base + suffix, containsNestedFunctionType: containsNestedFunctionType)
    }

    private static func argumentSource(
        _ argument: ProtoFields,
        types: TypeTable,
        names: JVMMetadataNames,
        depth: Int
    ) throws -> String? {
        try renderArgumentSource(argument, types: types, names: names, depth: depth)?.text
    }

    private static func renderArgumentSource(
        _ argument: ProtoFields,
        types: TypeTable,
        names: JVMMetadataNames,
        depth: Int
    ) throws -> RenderedSourceType? {
        let projection = argument.int32(1) ?? 2
        if projection == 3 { return .init(text: "*") }
        guard let resolved = try types.resolve(argument, inline: 2, indexed: 3),
              var type = try renderSourceType(resolved, types: types, names: names, depth: depth + 1) else { return nil }
        switch projection {
        case 0: type.text = "in " + type.text
        case 1: type.text = "out " + type.text
        default: break
        }
        return type
    }

    private static func hasTypeAnnotation(_ name: String, type: ProtoFields, names: JVMMetadataNames) throws -> Bool {
        for annotation in try type.messages(100) {
            if try names.resolve(annotation.int32(1)) == name { return true }
        }
        return false
    }

    private static func contextFunctionParameterCount(_ type: ProtoFields, names: JVMMetadataNames) throws -> Int {
        for annotation in try type.messages(100) where try names.resolve(annotation.int32(1)) == "kotlin/ContextFunctionTypeParams" {
            guard let argument = try annotation.message(2), let value = try argument.message(2),
                  let zigzag = value.varint(2), zigzag % 2 == 0, let count = Int(exactly: zigzag >> 1) else {
                throw JVMClassReader.Invalid()
            }
            return count
        }
        return 0
    }

    private static func functionArity(_ name: String) -> Int? {
        for prefix in ["kotlin/SuspendFunction", "kotlin/Function"] {
            if name.hasPrefix(prefix), let arity = Int(name.dropFirst(prefix.count)) { return arity }
        }
        return nil
    }

    private static func sourceClassName(_ name: String) -> String {
        name.replacingOccurrences(of: "/", with: ".")
    }

    mutating func cacheDecodedPayload(limit: Int) throws {
        guard kind != 4, isFileFacade != nil, let major = version.first, (1...2).contains(major) else { return }
        decodedPayload = (limit, try LeanParser.decodeKotlinMetadata(data1, limit: limit))
    }

    private func decodedData(limit: Int) throws -> [UInt8] {
        let bytes = if let decodedPayload, decodedPayload.limit == limit {
            decodedPayload.bytes
        } else {
            try LeanParser.decodeKotlinMetadata(data1, limit: limit)
        }
        guard let bytes else { throw JVMClassReader.Invalid() }
        return bytes
    }
}

private struct JVMMetadataNames {
    let strings: [String]
    let records: [ProtoFields]

    init(_ table: ProtoFields, strings: [String]) throws {
        self.strings = strings
        var records: [ProtoFields] = []
        for record in try table.messages(1) {
            let count = Int(record.int32(1) ?? 1)
            guard count > 0, count <= strings.count - records.count else { throw JVMClassReader.Invalid() }
            records.append(contentsOf: repeatElement(record, count: count))
        }
        self.records = records
    }

    func resolve(_ rawIndex: Int32?) throws -> String? {
        guard let rawIndex else { return nil }
        let index = Int(rawIndex)
        guard records.indices.contains(index) else { return nil }
        let record = records[index]
        let predefined = Int(record.int32(2) ?? -1)
        var name = record.string(6) ?? (Self.predefined.indices.contains(predefined) ? Self.predefined[predefined] : strings[index])
        let substring = try record.int32List(4)
        let replacement = try record.int32List(5)
        if substring.count >= 2 || replacement.count >= 2 {
            var units = Array(name.utf16)
            if substring.count >= 2 {
                let start = Int(substring[0]), end = Int(substring[1])
                if 0 <= start, start <= end, end <= units.count { units = Array(units[start..<end]) }
            }
            if replacement.count >= 2 {
                let from = UInt16(truncatingIfNeeded: replacement[0]), to = UInt16(truncatingIfNeeded: replacement[1])
                units = units.map { $0 == from ? to : $0 }
            }
            name = String(decoding: units, as: UTF16.self)
        }
        switch record.int32(3) {
        case 1: return name.replacingOccurrences(of: "$", with: ".")
        case 2: return String(name.dropFirst().dropLast()).replacingOccurrences(of: "$", with: ".")
        default: return name
        }
    }

    // Predefined StringTableTypes entries use the order in JvmNameResolverBase.
    private static let predefined = [
        "Any", "Nothing", "Unit", "Throwable", "Number", "Byte", "Double", "Float", "Int", "Long", "Short", "Boolean", "Char",
        "CharSequence", "String", "Comparable", "Enum", "Array",
        "ByteArray", "DoubleArray", "FloatArray", "IntArray", "LongArray", "ShortArray", "BooleanArray", "CharArray",
        "Cloneable", "Annotation",
        "collections/Iterable", "collections/MutableIterable", "collections/Collection", "collections/MutableCollection",
        "collections/List", "collections/MutableList", "collections/Set", "collections/MutableSet", "collections/Map",
        "collections/MutableMap", "collections/Map.Entry", "collections/MutableMap.MutableEntry",
        "collections/Iterator", "collections/MutableIterator", "collections/ListIterator", "collections/MutableListIterator",
    ].map { "kotlin/" + $0 }
}

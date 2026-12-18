import Foundation

extension LeanParser {
    static func typeArgumentsEndScan(_ input: [UInt64]) -> Int? {
        guard input.count >= 2 else { return nil }
        let count = Int(input[0])
        guard input.count == 2 + count else { return nil }
        guard let result = runScan(TypeArgumentsEndInput(
            tokens: Array(input.dropFirst(2)),
            startPos: input[1]
        )) else { return nil }
        guard result.endIndex <= UInt64(Int.max) else { return nil }
        return Int(result.endIndex)
    }
}

extension LeanParser {
    private typealias TypeDisplay = @convention(c) (
        UnsafePointer<UInt64>?, Int, UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>
    ) -> UnsafeMutablePointer<UInt8>?

    private static let typeDisplayEntry = featureSymbol("kswiftk_lean_type_display", as: TypeDisplay.self)

    static func renderTypeDisplay(nodes: [UInt64], names: [UInt8]) -> String {
        let render = requireLeanResult(typeDisplayEntry)
        return nodes.withUnsafeBufferPointer { nodes in
            names.withUnsafeBufferPointer { names in
                var size = 0
                let output = requireLeanResult(render(nodes.baseAddress, nodes.count, names.baseAddress, names.count, &size))
                defer { free(output) }
                return String(decoding: UnsafeBufferPointer(start: output, count: size), as: UTF8.self)
            }
        }
    }
}

extension LeanParser {
    enum TypeArgumentProjection: UInt8 {
        case invariant = 0
        case `in` = 1
        case out = 2
        case star = 3

        init(_ variance: TypeVariance?) {
            switch variance {
            case .invariant: self = .invariant
            case .in: self = .in
            case .out: self = .out
            case nil: self = .star
            }
        }
    }

    private typealias TypeArgumentSubstitution = @convention(c) (UnsafePointer<UInt8>?, Int) -> UInt8

    private static let typeArgumentSubstitutionEntry = featureSymbol(
        "kswiftk_lean_type_argument_substitution_projection", as: TypeArgumentSubstitution.self
    )

    static func typeArgumentSubstitutionProjection(_ chain: [UInt8]) -> TypeArgumentProjection {
        guard let select = typeArgumentSubstitutionEntry else {
            preconditionFailure("Lean type argument substitution is unavailable")
        }
        return chain.withUnsafeBufferPointer { tags in
            guard let projection = TypeArgumentProjection(rawValue: select(tags.baseAddress, tags.count)) else {
                preconditionFailure("Lean could not select a type argument projection")
            }
            return projection
        }
    }
}

extension LeanParser {
    private static let typeSignatureEncodingEntry = featureSymbol(
        "kswiftk_lean_parser_type_signature_encoding", as: LeanBatchCall.EntryPoint.self
    )

    private typealias TypeSignatureValueClassPolicy = @convention(c) (UInt8, UInt8, UInt8) -> UInt8

    private static let typeSignatureValueClassPolicyEntry = featureSymbol(
        "kswiftk_lean_parser_type_signature_value_class_policy", as: TypeSignatureValueClassPolicy.self
    )

    static func typeSignatureUsesValueClassUnderlyingType(
        nullabilityTag: UInt8, unboxValueClasses: Bool, preservePlatformNullability: Bool
    ) -> Bool? {
        switch typeSignatureValueClassPolicyEntry?(
            nullabilityTag, unboxValueClasses ? 1 : 0, preservePlatformNullability ? 1 : 0
        ) {
        case 0: false
        case 1: true
        default: nil
        }
    }

    static func typeSignatureEncoding(_ input: [UInt64]) -> String? {
        var capacity = max(16, input.count)
        while true {
            switch LeanBatchCall.invoke(typeSignatureEncodingEntry, input: input, outputCapacity: capacity) {
            case let .success(output):
                return String(decoding: output.map(UInt8.init), as: UTF8.self)
            case .failure(.outputTooSmall):
                guard capacity <= Int.max / 2 else { return nil }
                capacity *= 2
            case .failure:
                return nil
            }
        }
    }
}

extension LeanParser {
    private static let typeRefArgumentStepEntry = featureSymbol("kswiftk_lean_parser_type_ref_argument_step", as: TypeRefArgumentStep.self)

    private typealias TypeRefArgumentStep = @convention(c) (UInt8, UInt8) -> Int32

    enum TypeRefArgumentPhase: UInt8 {
        case opening = 0
        case firstArgument = 1
        case afterComma = 2
        case afterArgument = 3
    }

    enum TypeRefArgumentAction: Int32 {
        case reject = 0
        case opened = 1
        case close = 2
        case comma = 3
        case star = 4
        case invariant = 5
        case inProjection = 6
        case outProjection = 7
    }

    static func typeRefArgumentAction(
        for kind: TokenKind,
        phase: TypeRefArgumentPhase,
        diagnostics: DiagnosticEngine?,
        range: SourceRange?
    ) -> TypeRefArgumentAction? {
        guard let typeRefArgumentStepCall = typeRefArgumentStepEntry else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        let kindCode = UInt8(truncatingIfNeeded: tokenCode(kind).rawValue)
        let rawAction = typeRefArgumentStepCall(phase.rawValue, kindCode)
        guard let action = TypeRefArgumentAction(rawValue: rawAction) else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return action
    }
}

extension LeanParser {
    enum AliasConstructorOwnerArgument {
        case star
        case concrete
        case parameter(SymbolID)

        var word: UInt64 {
            switch self {
            case .star: UInt64.max
            case .concrete: UInt64.max - 1
            case let .parameter(symbol): UInt64(UInt32(bitPattern: symbol.rawValue))
            }
        }
    }

    struct AliasConstructorPlan {
        let aliasBoundTargets: [Int?]
        let constructorIndices: [Int]
        let reifiedIndices: Set<Int>
    }

    private static let typeAliasConstructorPlanEntry = featureSymbol(
        "kswiftk_lean_parser_type_alias_constructor_plan", as: WordPlan.self
    )

    static func typeAliasConstructorPlan(
        classCount: Int,
        parameterCount: Int,
        ownerArguments: [AliasConstructorOwnerArgument],
        aliasSymbols: [SymbolID],
        reifiedIndices: Set<Int>
    ) -> AliasConstructorPlan? {
        guard let classCount = UInt64(exactly: classCount) else { return nil }
        let entry = requireLeanResult(typeAliasConstructorPlanEntry)
        var input = [classCount, UInt64(parameterCount), UInt64(ownerArguments.count), UInt64(aliasSymbols.count)]
        input.append(contentsOf: ownerArguments.map(\.word))
        input.append(contentsOf: aliasSymbols.map { UInt64(UInt32(bitPattern: $0.rawValue)) })
        input.append(contentsOf: reifiedIndices.compactMap(UInt64.init(exactly:)))
        var output = [UInt64](repeating: 0, count: 2 + parameterCount + reifiedIndices.count)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        if written == 1, output[0] == 0 { return nil }
        let constructorStart = 2 + ownerArguments.count
        precondition(written >= UInt64(constructorStart) && written <= UInt64(output.count) && output[0] == 1,
                     "Invalid Lean type alias constructor plan")
        precondition(output[1] <= written - UInt64(constructorStart), "Invalid Lean constructor parameter count")
        let reifiedStart = constructorStart + Int(output[1])
        return AliasConstructorPlan(
            aliasBoundTargets: output[2 ..< constructorStart].map { $0 == UInt64.max ? nil : Int($0) },
            constructorIndices: output[constructorStart ..< reifiedStart].map(Int.init),
            reifiedIndices: Set(output[reifiedStart ..< Int(written)].map(Int.init))
        )
    }
}

extension LeanParser {
    private typealias LoadTypeVariableNode = @convention(c) (UnsafeMutableRawPointer, UInt32) -> UInt64
    private typealias ReadTypeVariableChild = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32
    private typealias TypeVariableSearch = @convention(c) (
        UInt32, UnsafeMutableRawPointer, LoadTypeVariableNode, ReadTypeVariableChild
    ) -> Int32

    private static let typeVariableSearchEntry = featureSymbol(
        "kswiftk_lean_parser_contains_type_variable", as: TypeVariableSearch.self
    )

    enum TypeVariableNode {
        case parameter(isMapped: Bool, isCaptured: Bool)
        case children([TypeID])
    }

    private final class TypeVariableIO {
        let loadNode: (TypeID) -> TypeVariableNode
        var children: [TypeID] = []

        init(loadNode: @escaping (TypeID) -> TypeVariableNode) {
            self.loadNode = loadNode
        }
    }

    static func containsTypeVariable(
        root: TypeID,
        loadNode: @escaping (TypeID) -> TypeVariableNode
    ) -> Bool? {
        guard let search = typeVariableSearchEntry else { return nil }
        let io = TypeVariableIO(loadNode: loadNode)
        let result = withExtendedLifetime(io) {
            search(
                UInt32(bitPattern: root.rawValue), Unmanaged.passUnretained(io).toOpaque(),
                { context, rawID in
                    let io = Unmanaged<TypeVariableIO>.fromOpaque(context).takeUnretainedValue()
                    switch io.loadNode(TypeID(rawValue: Int32(bitPattern: rawID))) {
                    case let .parameter(isMapped, isCaptured):
                        return (isMapped ? 1 : 0) | (isCaptured ? 2 : 0)
                    case let .children(children):
                        io.children = children
                        return UInt64(children.count) << 2
                    }
                },
                { context, index in
                    let io = Unmanaged<TypeVariableIO>.fromOpaque(context).takeUnretainedValue()
                    return UInt32(bitPattern: io.children[index].rawValue)
                }
            )
        }
        switch result {
        case 0: return false
        case 1: return true
        default: return nil
        }
    }
}

extension LeanParser {
    static func typeAliasCycles(aliases: [(id: SymbolID, underlying: TypeID)], types: TypeSystem) -> [Int]? {
        guard !aliases.isEmpty else { return [] }
        var reachableTypes: [TypeID] = []
        var indexByType: [TypeID: UInt64] = [:]
        var input: [UInt64] = [UInt64(aliases.count), 0]

        func typeWord(_ type: TypeID) -> UInt64 {
            if let index = indexByType[type] { return index }
            reachableTypes.append(type)
            let index = UInt64(reachableTypes.count)
            indexByType[type] = index
            return index
        }

        func symbolWord(_ symbol: SymbolID) -> UInt64 {
            UInt64(UInt32(bitPattern: symbol.rawValue)) + 1
        }

        func appendArguments(_ arguments: [TypeArg]) {
            for argument in arguments {
                switch argument {
                case let .invariant(type), let .out(type), let .in(type):
                    input.append(typeWord(type))
                case .star:
                    input.append(0)
                }
            }
        }

        for alias in aliases {
            input.append(symbolWord(alias.id))
            input.append(typeWord(alias.underlying))
        }

        var next = 0
        while next < reachableTypes.count {
            switch types.kind(of: reachableTypes[next]) {
            case let .classType(type):
                input.append(symbolWord(type.classSymbol))
                input.append(UInt64(type.args.count + type.enclosingTypeArgs.count))
                appendArguments(type.args)
                appendArguments(type.enclosingTypeArgs)
            case let .functionType(type):
                input.append(0)
                input.append(UInt64(type.contextReceivers.count + type.params.count + 2))
                for child in type.contextReceivers { input.append(typeWord(child)) }
                input.append(type.receiver.map(typeWord) ?? 0)
                for child in type.params { input.append(typeWord(child)) }
                input.append(typeWord(type.returnType))
            case let .intersection(parts):
                input.append(0)
                input.append(UInt64(parts.count))
                for child in parts { input.append(typeWord(child)) }
            case let .kClassType(type):
                input.append(0)
                input.append(1)
                input.append(typeWord(type.argument))
            default:
                input.append(0)
                input.append(0)
            }
            next += 1
        }
        input[1] = UInt64(reachableTypes.count)
        guard let result = runScan(TypeAliasCyclesInput(words: input)),
              result.valid != 0,
              result.cyclic.allSatisfy({ $0 < UInt64(aliases.count) })
        else { return nil }
        return result.cyclic.map(Int.init)
    }
}

extension LeanParser {
    private typealias TypeAnnotationScopeQuery = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt64) -> UInt64
    private typealias TypeAnnotationScopeEmit = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32) -> Void
    private typealias TypeAnnotationScopeEntry = @convention(c) (
        UnsafeMutableRawPointer, TypeAnnotationScopeQuery, TypeAnnotationScopeEmit, UInt32
    ) -> UInt64

    private static let typeAnnotationScopeEntry = featureSymbol(
        "kswiftk_lean_parser_type_annotation_parameter_scope", as: TypeAnnotationScopeEntry.self
    )

    private enum TypeAnnotationScopeOperation: UInt8 {
        case owner = 0
        case parent = 1
        case nominalParameters = 2
        case aliasParameters = 3
        case signatureParameters = 4
        case parameter = 5
    }

    private final class TypeAnnotationScopeLookup {
        let symbols: SymbolTable
        let types: TypeSystem
        var parameters: [SymbolID] = []
        var bindings: [InternedString: SymbolID] = [:]

        init(symbols: SymbolTable, types: TypeSystem) {
            self.symbols = symbols
            self.types = types
        }

        func query(_ operation: TypeAnnotationScopeOperation, _ index: UInt64) -> UInt64 {
            let owner = SymbolID(rawValue: Int32(bitPattern: UInt32(truncatingIfNeeded: index)))
            switch operation {
            case .owner:
                symbols.ensureLazyImportedMetadataLoaded(for: owner)
                guard let symbol = symbols.symbol(owner) else { return 0 }
                let kind = symbol.kind.typeAnnotationScopeOwnerCode
                let inner: UInt64 = symbol.flags.contains(.innerClass) ? 4 : 0
                let local: UInt64 = symbol.flags.contains(.localDeclSynthetic) ? 8 : 0
                return kind | inner | local
            case .parent:
                guard let parent = symbols.parentSymbol(for: owner) else { return .max }
                return UInt64(UInt32(bitPattern: parent.rawValue))
            case .nominalParameters:
                parameters = types.nominalTypeParameterSymbols(for: owner)
            case .aliasParameters:
                parameters = symbols.typeAliasTypeParameters(for: owner)
            case .signatureParameters:
                parameters = symbols.functionSignature(for: owner)?.typeParameterSymbols ?? []
            case .parameter:
                guard let index = Int(exactly: index), parameters.indices.contains(index) else { return .max }
                let parameter = parameters[index]
                guard let name = symbols.name(of: parameter) else { return .max }
                return (UInt64(UInt32(bitPattern: name.rawValue)) << 32)
                    | UInt64(UInt32(bitPattern: parameter.rawValue))
            }
            return UInt64(parameters.count)
        }
    }

    static func typeAnnotationParameters(
        for owner: SymbolID, symbols: SymbolTable, types: TypeSystem
    ) -> [InternedString: SymbolID]? {
        guard let entry = typeAnnotationScopeEntry else { return nil }
        let lookup = TypeAnnotationScopeLookup(symbols: symbols, types: types)
        let status = withExtendedLifetime(lookup) {
            entry(
                Unmanaged.passUnretained(lookup).toOpaque(),
                { state, operation, index in
                    guard let operation = TypeAnnotationScopeOperation(rawValue: operation) else { return .max }
                    return Unmanaged<TypeAnnotationScopeLookup>.fromOpaque(state)
                        .takeUnretainedValue().query(operation, index)
                },
                { state, name, symbol in
                    let lookup = Unmanaged<TypeAnnotationScopeLookup>.fromOpaque(state).takeUnretainedValue()
                    lookup.bindings[InternedString(rawValue: Int32(bitPattern: name))] =
                        SymbolID(rawValue: Int32(bitPattern: symbol))
                },
                UInt32(bitPattern: owner.rawValue)
            )
        }
        return status == 0 ? lookup.bindings : nil
    }
}

extension LeanParser {
    private typealias LoadAliasType = @convention(c) (UnsafeMutableRawPointer, UInt32) -> UInt64
    private typealias ReadAliasTypeChild = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias ComputeAliasParameterVariance = @convention(c) (
        UInt32, UInt32, UInt64, UnsafeMutableRawPointer, LoadAliasType, ReadAliasTypeChild
    ) -> UInt64

    private static let aliasParameterVarianceEntry = featureSymbol(
        "kswiftk_lean_parser_alias_parameter_variance", as: ComputeAliasParameterVariance.self
    )

    private final class AliasTypeSource {
        private let types: TypeSystem
        private(set) var children: [UInt64] = []

        init(types: TypeSystem) {
            self.types = types
        }

        // A set high bit marks a parameter symbol. Otherwise the word is the child count.
        // Lean reads this node's children before requesting another node.
        func load(_ rawType: UInt32) -> UInt64 {
            let type = TypeID(rawValue: Int32(bitPattern: rawType))
            switch types.kind(of: type) {
            case let .typeParam(parameter):
                return (1 << 63) | UInt64(UInt32(bitPattern: parameter.symbol.rawValue))
            case let .classType(nominal):
                let variances = types.nominalTypeParameterVariances(for: nominal.classSymbol)
                children = nominal.args.enumerated().map { index, argument in
                    switch argument {
                    case let .invariant(type):
                        Self.child(type, index < variances.count ? variances[index] : .invariant)
                    case let .out(type):
                        Self.child(type, .out)
                    case let .in(type):
                        Self.child(type, .in)
                    case .star:
                        UInt64(3) << 32
                    }
                }
            case let .functionType(function):
                children = [Self.child(function.returnType, .out)]
                children.append(contentsOf: function.contextReceivers.map { Self.child($0, .in) })
                if let receiver = function.receiver {
                    children.append(Self.child(receiver, .in))
                }
                children.append(contentsOf: function.params.map { Self.child($0, .in) })
            case let .kClassType(kClass):
                children = [Self.child(kClass.argument, .out)]
            case let .intersection(parts):
                children = parts.map { Self.child($0, .out) }
            default:
                children = []
            }
            return UInt64(children.count)
        }

        private static func child(_ type: TypeID, _ variance: TypeVariance) -> UInt64 {
            let direction: UInt64 = switch variance {
            case .invariant: 0
            case .out: 1
            case .in: 2
            }
            return (direction << 32) | UInt64(UInt32(bitPattern: type.rawValue))
        }
    }

    static func aliasParameterVariance(
        _ parameter: SymbolID, in type: TypeID, types: TypeSystem, maxDepth: Int
    ) -> TypeVariance? {
        let compute = requireLeanResult(aliasParameterVarianceEntry)
        let source = AliasTypeSource(types: types)
        let tag = withExtendedLifetime(source) {
            compute(
                UInt32(bitPattern: type.rawValue), UInt32(bitPattern: parameter.rawValue), UInt64(maxDepth),
                Unmanaged.passUnretained(source).toOpaque(),
                { context, type in
                    Unmanaged<AliasTypeSource>.fromOpaque(context).takeUnretainedValue().load(type)
                },
                { context, index in
                    Unmanaged<AliasTypeSource>.fromOpaque(context).takeUnretainedValue().children[index]
                }
            )
        }
        switch tag {
        case 0: return nil
        case 1: return .out
        case 2: return .in
        case 3: return .invariant
        default: preconditionFailure("Invalid Lean alias parameter variance tag: \(tag)")
        }
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: the
    /// symbol is resolved once, and a missing symbol disables only this
    /// feature without affecting others.
    private static let captureVarianceScalarBinding: CaptureVarianceScalar? = {
        CaptureVarianceScalar(resolve: resolveFeatureSymbol)
    }()

    static func captureVarianceComposition(
        outer: LeanBindings.CaptureVariance,
        inner: LeanBindings.CaptureVariance
    ) -> LeanBindings.CaptureVariance? {
        captureVarianceScalarBinding?.call(CaptureVarianceInput(outer: outer, inner: inner))?.variance
    }
}

extension LeanParser {
    private typealias EmitProjectedReceiverVariance = @convention(c) (
        UnsafeMutableRawPointer, UnsafePointer<CChar>
    ) -> Void

    private typealias LoadProjectedReceiverVariance = @convention(c) (
        UnsafeMutableRawPointer, EmitProjectedReceiverVariance
    ) -> Void

    private static let projectedReceiverVarianceEntry = featureSymbol(
        "kswiftk_lean_parser_projected_receiver_variance",
        as: LoadProjectedReceiverVariance.self
    )

    // Like bindings, both caches are process-lifetime. In particular a failed
    // lookup or a malformed policy remains unavailable, and the borrowed C
    // string is copied and decoded before the callback returns.
    private static let cachedProjectedReceiverVariance: ProjectedReceiverVariancePolicy? = {
        guard let load = projectedReceiverVarianceEntry else { return nil }
        var policy: ProjectedReceiverVariancePolicy?
        withUnsafeMutablePointer(to: &policy) { state in
            load(state) { state, rules in
                state.assumingMemoryBound(to: ProjectedReceiverVariancePolicy?.self).pointee =
                    ProjectedReceiverVariancePolicy(serialized: String(cString: rules))
            }
        }
        return policy
    }()

    static func projectedReceiverVariancePolicy() -> ProjectedReceiverVariancePolicy? {
        cachedProjectedReceiverVariance
    }
}

extension LeanParser {
    private static let liftedTypeArgumentSubstitutionEntry = featureSymbol(
        "kswiftk_lean_batch_lifted_type_argument_substitution", as: LeanBatchCall.EntryPoint.self
    )

    static func liftedTypeArgumentSubstitution(
        variables: [TypeVarID?],
        arguments: [TypeArg]
    ) -> [TypeVarID: TypeID]? {
        let variableWords = variables.map { variable in
            variable.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? UInt64.max
        }
        let argumentWords = arguments.map { argument -> UInt64 in
            switch argument {
            case let .invariant(type): UInt64(UInt32(bitPattern: type.rawValue))
            case let .out(type): (1 << 32) | UInt64(UInt32(bitPattern: type.rawValue))
            case let .in(type): (2 << 32) | UInt64(UInt32(bitPattern: type.rawValue))
            case .star: 3 << 32
            }
        }
        guard case let .success(output) = LeanBatchCall.invoke(
            liftedTypeArgumentSubstitutionEntry,
            input: [UInt64(variables.count)] + variableWords + argumentWords,
            outputCapacity: 2 * min(variables.count, arguments.count)
        ), output.count.isMultiple(of: 2) else { return nil }

        var substitution: [TypeVarID: TypeID] = [:]
        for index in stride(from: 0, to: output.count, by: 2) {
            guard let variable = UInt32(exactly: output[index]),
                  let type = UInt32(exactly: output[index + 1])
            else { return nil }
            substitution[TypeVarID(rawValue: Int32(bitPattern: variable))] = TypeID(rawValue: Int32(bitPattern: type))
        }
        return substitution
    }
}

extension LeanParser {
    private static let projectionSubtypeScalarBinding: ProjectionSubtypeScalar? = {
        ProjectionSubtypeScalar(resolve: resolveFeatureSymbol)
    }()

    static func projectionSubtypeDecision(
        lhs: LeanBindings.ProjectionKind,
        rhs: LeanBindings.ProjectionKind,
        oracleForward: Bool,
        oracleBackward: Bool
    ) -> Bool? {
        projectionSubtypeScalarBinding?.call(ProjectionSubtypeInput(
            lhs: lhs,
            rhs: rhs,
            oracleForward: oracleForward,
            oracleBackward: oracleBackward
        ))?.accepted
    }
}

extension LeanParser {
    private static let nullabilitySubtypeScalarBinding: NullabilitySubtypeScalar? = {
        NullabilitySubtypeScalar(resolve: resolveFeatureSymbol)
    }()

    static func nullabilitySubtypeDecision(
        lhs: LeanBindings.Nullability,
        rhs: LeanBindings.Nullability
    ) -> Bool? {
        nullabilitySubtypeScalarBinding?.call(NullabilitySubtypeInput(lhs: lhs, rhs: rhs))?.accepted
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let substituteNullabilityScalarBinding: SubstituteNullabilityScalar? = {
        SubstituteNullabilityScalar(resolve: resolveFeatureSymbol)
    }()

    static func substituteNullabilityDecision(
        hasCapture: Bool,
        hasEntry: Bool,
        nullability: LeanBindings.ParamNullability,
        concreteNullable: Bool
    ) -> LeanBindings.SubstOutcome? {
        substituteNullabilityScalarBinding?.call(SubstituteNullabilityInput(
            hasCapture: hasCapture,
            hasEntry: hasEntry,
            nullability: nullability,
            concreteNullable: concreteNullable
        ))?.outcome
    }
}

extension LeanParser {
    private static let subtypeDecompositionScalarBinding: SubtypeDecompositionScalar? = {
        SubtypeDecompositionScalar(resolve: resolveFeatureSymbol)
    }()

    static func subtypeDecompositionDecision(
        rightIsNullable: Bool,
        shape: LeanBindings.SubtypeShape
    ) -> LeanBindings.Decomposition? {
        subtypeDecompositionScalarBinding?.call(SubtypeDecompositionInput(
            rightIsNullable: rightIsNullable,
            shape: shape
        ))?.decomposition
    }
}

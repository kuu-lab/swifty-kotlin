import Foundation

// MARK: - TypeSupport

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

// MARK: - TypeConstraintSupport

package enum LeanGCRootLivenessPlanner {
    private static let solve = LeanParser.featureSymbol("kswiftk_lean_parser_gc_root_liveness", as: LeanParser.WordPlan.self)

    package static func packedRows(
        rootCount: Int, blockStarts: [Int], successors: [[Int]], uses: [[Int]], defs: [[Int]]
    ) -> [UInt64]? {
        guard let solve, rootCount > 0, rootCount <= Int.max - 63, blockStarts.first == 0,
              blockStarts.count == successors.count, uses.count == defs.count else { return nil }
        let wordsPerBlock = (rootCount + 63) / 64
        guard blockStarts.count <= Int.max / 2 / wordsPerBlock else { return nil }
        var input = [UInt64(blockStarts.count), UInt64(rootCount)]
        for (block, start) in blockStarts.enumerated() {
            let end = block + 1 < blockStarts.count ? blockStarts[block + 1] : uses.count
            guard start < end, end <= uses.count else { return nil }
            input.append(UInt64(successors[block].count))
            for successor in successors[block] {
                guard blockStarts.indices.contains(successor) else { return nil }
                input.append(UInt64(successor))
            }
            let eventCountIndex = input.count
            input.append(0)
            for instruction in start ..< end {
                for bit in uses[instruction] {
                    guard (0 ..< rootCount).contains(bit) else { return nil }
                    input.append(UInt64(bit) << 1)
                }
                for bit in defs[instruction] {
                    guard (0 ..< rootCount).contains(bit) else { return nil }
                    input.append((UInt64(bit) << 1) | 1)
                }
            }
            input[eventCountIndex] = UInt64(input.count - eventCountIndex - 1)
        }
        var output = [UInt64](repeating: 0, count: blockStarts.count * wordsPerBlock * 2)
        let count = input.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { output in
                solve(input.baseAddress!, input.count, output.baseAddress!, output.count)
            }
        }
        return count == UInt64(output.count) ? output : nil
    }
}

extension LeanParser {
    enum AbstractActualMemberQuery: UInt8 {
        case expectCount = 0
        case actualCount = 1
        case expectDeclaration = 2
        case expectHasSignature = 3
        case expectName = 4
        case actualName = 5
        case actualDeclaration = 6
        case signaturesMatch = 7
        case inheritAbstract = 8
    }

    private typealias MemberQuery = @convention(c) (UnsafeMutableRawPointer, UInt8, Int, Int) -> UInt
    private typealias InheritAbstractActualMemberFlags = @convention(c) (
        UnsafeMutableRawPointer, MemberQuery, UInt8, UInt8, UInt8, UInt8
    ) -> UInt8

    private static let inheritAbstractActualMemberFlagsEntry = featureSymbol(
        "kswiftk_lean_parser_inherit_abstract_actual_member_flags", as: InheritAbstractActualMemberFlags.self
    )

    private static let abstractActualMemberQuery: MemberQuery = { context, rawQuery, expected, actual in
        guard let query = AbstractActualMemberQuery(rawValue: rawQuery) else {
            preconditionFailure("Lean requested an invalid abstract actual member query")
        }
        let callback = context.assumingMemoryBound(to: ((AbstractActualMemberQuery, Int, Int) -> UInt).self)
        return callback.pointee(query, expected, actual)
    }

    static func inheritAbstractActualMemberFlags(
        expectIsClass: Bool,
        actualIsClass: Bool,
        expectIsAbstract: Bool,
        actualIsAbstract: Bool,
        query: (AbstractActualMemberQuery, Int, Int) -> UInt
    ) {
        guard let inherit = inheritAbstractActualMemberFlagsEntry else {
            preconditionFailure("Lean abstract actual member selection is unavailable")
        }
        let succeeded = withoutActuallyEscaping(query) { query in
            var callback = query
            return withUnsafeMutablePointer(to: &callback) { context in
                inherit(
                    UnsafeMutableRawPointer(context), abstractActualMemberQuery,
                    expectIsClass ? 1 : 0, actualIsClass ? 1 : 0,
                    expectIsAbstract ? 1 : 0, actualIsAbstract ? 1 : 0
                )
            }
        }
        precondition(succeeded == 1, "Lean failed to select abstract actual members")
    }
}

extension LeanParser {
    static func adaptedReferenceTarget(
        _ input: AdaptedReferenceTargetInput
    ) -> AdaptedReferenceTargetResult? {
        runWordBatch([input])?.first
    }
}

extension LeanParser {
    enum ClassifierScopeKind: UInt8 {
        case ordinary = 1
        case file = 2
        case explicitImport = 3
        case defaultImport = 4
        case starImport = 5

        func encode(hasMatches: Bool) -> UInt8 {
            (rawValue << 1) | (hasMatches ? 1 : 0)
        }
    }

    enum ClassifierLookupQuery: UInt8 {
        case next = 0
        case saveFile = 1
        case saveStar = 2
        case splitDefaults = 3
    }

    enum ClassifierLookupWinner: UInt64 {
        case none = 0
        case current = 1
        case file = 2
        case builtin = 3
        case starImport = 4
        case defaultImport = 5
    }

    private typealias ClassifierQuery = @convention(c) (UnsafeRawPointer, UInt8) -> UInt8
    private typealias ClassifierEntry = @convention(c) (UnsafeRawPointer, ClassifierQuery) -> UInt64
    private static let classifierLookupEntry = featureSymbol(
        "kswiftk_lean_parser_classifier_lookup", as: ClassifierEntry.self
    )

    static func classifierLookup(query: (ClassifierLookupQuery) -> UInt8) -> ClassifierLookupWinner? {
        guard let entry = classifierLookupEntry else { return nil }
        return withoutActuallyEscaping(query) { callback in
            withUnsafePointer(to: callback) { context in
                let winner = entry(context) { context, operation in
                    let query = context.assumingMemoryBound(to: ((ClassifierLookupQuery) -> UInt8).self).pointee
                    return query(ClassifierLookupQuery(rawValue: operation)!)
                }
                return ClassifierLookupWinner(rawValue: winner)
            }
        }
    }
}

extension LeanParser {
    /// Encodes one enclosing lambda for `ComposableContext.lean`. The bit
    /// layout must match `disallowedBit`, `composableBit`, `inlineLambdaBit`,
    /// and `inlineAnonymousFunctionBit` in the Lean proof module.
    static func composableLambdaFacts(
        isDisallowed: Bool,
        isComposable: Bool,
        isInlineLambda: Bool,
        isInlineAnonymousFunction: Bool
    ) -> UInt64 {
        var facts: UInt64 = 0
        if isDisallowed { facts |= 1 }
        if isComposable { facts |= 2 }
        if isInlineLambda { facts |= 4 }
        if isInlineAnonymousFunction { facts |= 8 }
        return facts
    }

    /// Runs the Lean composable-context state machine for one call context.
    static func composableContextStatus(
        lambdaFacts: [UInt64],
        hasFunction: Bool,
        isComposable: Bool,
        isReadOnly: Bool,
        isSuppressed: Bool
    ) -> ComposableContextResult? {
        runScan(ComposableContextInput(
            lambdaFacts: lambdaFacts,
            hasFunction: hasFunction,
            isComposable: isComposable,
            isReadOnly: isReadOnly,
            isSuppressed: isSuppressed
        ))
    }
}

extension LeanParser {
    enum UpperBoundKind: UInt8 {
        case other = 0
        case primitive = 1
        case stringStruct = 2
        case classType = 3
        case interfaceType = 4
    }

    private typealias ReadUpperBoundKind = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt8
    private typealias CheckUpperBoundSubtype = @convention(c) (UnsafeMutableRawPointer, Int, Int) -> UInt8
    private typealias EmitUpperBoundConflict = @convention(c) (UnsafeMutableRawPointer, Int, Int) -> Void
    private typealias ConflictingClassUpperBounds = @convention(c) (
        UnsafeMutableRawPointer, Int, ReadUpperBoundKind, CheckUpperBoundSubtype, EmitUpperBoundConflict
    ) -> UInt8

    private static let conflictingClassUpperBoundsEntry = featureSymbol(
        "kswiftk_lean_parser_conflicting_class_upper_bounds", as: ConflictingClassUpperBounds.self
    )

    private final class UpperBoundContext {
        let kindAt: (Int) -> UpperBoundKind
        let isSubtype: (Int, Int) -> Bool
        var conflict: (left: Int, right: Int)?

        init(kindAt: @escaping (Int) -> UpperBoundKind, isSubtype: @escaping (Int, Int) -> Bool) {
            self.kindAt = kindAt
            self.isSubtype = isSubtype
        }
    }

    static func firstConflictingClassUpperBounds(
        count: Int,
        diagnostics: DiagnosticEngine,
        at range: SourceRange?,
        kindAt: @escaping (Int) -> UpperBoundKind,
        isSubtype: @escaping (Int, Int) -> Bool
    ) -> (left: Int, right: Int)? {
        guard count > 1 else { return nil }
        guard let selectConflict = conflictingClassUpperBoundsEntry else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }

        let context = UpperBoundContext(kindAt: kindAt, isSubtype: isSubtype)
        let ok = withExtendedLifetime(context) {
            selectConflict(
                Unmanaged.passUnretained(context).toOpaque(),
                count,
                { state, index in
                    Unmanaged<UpperBoundContext>.fromOpaque(state).takeUnretainedValue().kindAt(index).rawValue
                },
                { state, left, right in
                    let context = Unmanaged<UpperBoundContext>.fromOpaque(state).takeUnretainedValue()
                    return context.isSubtype(left, right) ? 1 : 0
                },
                { state, left, right in
                    Unmanaged<UpperBoundContext>.fromOpaque(state).takeUnretainedValue().conflict = (left, right)
                }
            )
        }
        guard ok != 0 else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return context.conflict
    }
}

extension LeanParser {
    static func constraintBoundInsert(input: [UInt64], capacity: Int) -> [UInt64]? {
        guard let result = runScan(
            ConstraintBoundInsertInput(words: input),
            capacityBoost: capacity + 4
        ), result.valid != 0, result.output.count <= capacity else { return nil }
        return result.output
    }
}

extension LeanParser {
    typealias ConstraintSolutionCandidate = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32
    typealias ConstraintSolutionSubtype = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32) -> UInt8
    typealias ConstraintSolutionEmit = @convention(c) (
        UnsafeMutableRawPointer, UInt8, Int, UInt32, UInt32
    ) -> Void
    private typealias ConstraintSolutionSelection = @convention(c) (
        UnsafePointer<UInt64>?, Int, Int, UInt32, UnsafeMutableRawPointer,
        ConstraintSolutionCandidate, ConstraintSolutionCandidate,
        ConstraintSolutionSubtype, ConstraintSolutionEmit
    ) -> Int32

    private static let constraintSolutionSelectionEntry = featureSymbol(
        "kswiftk_lean_parser_select_constraint_solutions", as: ConstraintSolutionSelection.self
    )

    static func selectConstraintSolutions(
        input: [UInt64],
        rowCount: Int,
        errorType: UInt32,
        context: UnsafeMutableRawPointer,
        lowerCandidate: ConstraintSolutionCandidate,
        upperCandidate: ConstraintSolutionCandidate,
        isSubtype: ConstraintSolutionSubtype,
        emit: ConstraintSolutionEmit
    ) -> Bool {
        guard rowCount >= 0, let entry = constraintSolutionSelectionEntry
        else { return false }
        let (inputCount, overflow) = rowCount.multipliedReportingOverflow(by: 4)
        guard !overflow, input.count == inputCount else { return false }
        return input.withUnsafeBufferPointer { buffer in
            entry(
                buffer.baseAddress, buffer.count, rowCount, errorType, context,
                lowerCandidate, upperCandidate, isSubtype, emit
            ) == 1
        }
    }
}

extension LeanParser {
    private typealias ExpectActualTypeShapeMatcher = @convention(c) (
        UnsafePointer<UInt64>?, Int
    ) -> UInt8

    private static let expectActualTypeShapeEntry = featureSymbol(
        "kswiftk_lean_parser_match_expect_actual_type_shape", as: ExpectActualTypeShapeMatcher.self
    )

    static func matchExpectActualTypeShape(words: [UInt64]) -> Bool {
        guard let match = expectActualTypeShapeEntry else {
            preconditionFailure("Lean expect/actual type shape matching is unavailable")
        }
        let result = words.withUnsafeBufferPointer { buffer in
            match(buffer.baseAddress, buffer.count)
        }
        switch result {
        case 0: return false
        case 1: return true
        default: preconditionFailure("Lean returned an invalid expect/actual type shape decision")
        }
    }
}

extension LeanParser {
    enum IntegerWidth: UInt8 {
        case int32 = 32
        case int64 = 64
    }

    enum IntegerOperation: UInt8 {
        case add = 0
        case subtract = 1
        case multiply = 2
        case divide = 3
        case remainder = 4
        case bitwiseAnd = 5
        case bitwiseOr = 6
        case bitwiseXor = 7
        case shl = 8
        case shr = 9
        case ushr = 10
        case signedNarrow = 11
        case unsignedNarrow = 12
        case narrowedShr = 13
    }

    enum IntegerEvaluationError: Error {
        case divisionByZero
        case unavailable
    }

    static func evaluateFixedWidthInteger(
        width: IntegerWidth, operation: IntegerOperation, lhs: Int64, rhs: Int64
    ) throws(IntegerEvaluationError) -> Int64 {
        guard let result = runWordBatch([ConstantIntegerArithmeticInput(
            widthCode: width.rawValue,
            opCode: operation.rawValue,
            lhs: UInt64(bitPattern: lhs),
            rhs: UInt64(bitPattern: rhs)
        )])?.first else {
            throw .unavailable
        }
        guard result.valid != 0 else { throw .divisionByZero }
        return Int64(bitPattern: result.value)
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let flatStringReturnScalarBinding: FlatStringReturnScalar? = {
        FlatStringReturnScalar(resolve: resolveFeatureSymbol)
    }()

    static func flatStringReturnMode(resultIsAggregate: Bool, bridgeable: Bool) -> LeanBindings.RestoreMode? {
        flatStringReturnScalarBinding?.call(FlatStringReturnInput(resultIsAggregate: resultIsAggregate, bridgeable: bridgeable))?.mode
    }
}

extension LeanParser {
    /// Floating-point range membership plans use the generated word-ABI batch
    /// dispatch because type identities are full-width words.
    static func floatingPointRangeContainsDecision(
        _ input: FloatingPointRangeContainsInput
    ) -> FloatingPointRangeContainsResult? {
        runWordBatch([input])?.first
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let glbDecisionScalarBinding: GlbDecisionScalar? = {
        GlbDecisionScalar(resolve: resolveFeatureSymbol)
    }()

    static func glbSelection(
        isEmpty: Bool, allEqual: Bool, containsNothing: Bool,
        containsNullableNothing: Bool, nullableNothingSubsumesAll: Bool
    ) -> LeanBindings.GlbResult? {
        glbDecisionScalarBinding?.call(GlbDecisionInput(
            isEmpty: isEmpty, allEqual: allEqual, containsNothing: containsNothing,
            containsNullableNothing: containsNullableNothing, nullableNothingSubsumesAll: nullableNothingSubsumesAll
        ))?.decision
    }
}

extension LeanParser {
    static func kirRelocatedLabelTargets(
        rows: [UInt64], hasExistingMax: Bool, existingMaxBits: UInt64, rowCount: Int
    ) -> [UInt64]? {
        guard let result = runScan(KIRLabelRelocationScanInput(
            rows: rows, hasExistingMax: hasExistingMax, existingMax: existingMaxBits
        )), result.valid, result.targets.count == rowCount else { return nil }
        return result.targets
    }
}

extension LeanParser {
    static func kirLabelFailureIndices(_ input: [UInt64], limit: Int, bodyCount: Int) -> [Int]? {
        guard input.count >= 2, limit > 0 else { return nil }
        guard let result = runScan(KIRLabelVerificationInput(words: input)), result.valid != 0 else { return nil }
        var indices: [Int] = []
        for rawIndex in result.failures {
            guard let index = Int(exactly: rawIndex), index > (indices.last ?? -1), index < bodyCount else {
                return nil
            }
            indices.append(index)
        }
        return indices
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let lubNullabilityScalarBinding: LubNullabilityScalar? = {
        LubNullabilityScalar(resolve: resolveFeatureSymbol)
    }()

    static func lubNullabilityDecision(anyMarked: Bool, anyCapable: Bool, baseCapable: Bool) -> LeanBindings.LubWrap? {
        lubNullabilityScalarBinding?.call(LubNullabilityInput(anyMarked: anyMarked, anyCapable: anyCapable, baseCapable: baseCapable))?.decision
    }
}

extension LeanParser {
    static func canonicalizeMangledTypeParameterIDs(_ bytes: [UInt8]) -> [UInt8]? {
        // Each token consumes at least two bytes, and its canonical index can add digits.
        let maximumTokenCount = bytes.count / 2
        let extraDigitsPerToken = String(maximumTokenCount).utf8.count - 1
        let (extraBytes, overflow) = maximumTokenCount.multipliedReportingOverflow(by: extraDigitsPerToken)
        guard !overflow,
              let result = runScan(MangledTypeParameterIDsInput(bytes: bytes), capacityBoost: extraBytes / 8 + 1),
              let byteCountWord = result.words.first,
              byteCountWord <= UInt64(Int.max)
        else { return nil }
        let byteCount = Int(byteCountWord)
        let packedWordCount = byteCount / 8 + (byteCount % 8 == 0 ? 0 : 1)
        guard result.words.count == 1 + packedWordCount else { return nil }
        var output: [UInt8] = []
        output.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = result.words[1 + index / 8]
            output.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }
        return output
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let nominalAlignmentScalarBinding: NominalAlignmentScalar? = {
        NominalAlignmentScalar(resolve: resolveFeatureSymbol)
    }()

    static func nominalAlignmentDecision(nullabilityOk: Bool, sameSymbol: Bool, reachable: Bool) -> LeanBindings.Alignment? {
        nominalAlignmentScalarBinding?.call(NominalAlignmentInput(nullabilityOk: nullabilityOk, sameSymbol: sameSymbol, reachable: reachable))?.alignment
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let nullAssertPlanScalarBinding: NullAssertPlanScalar? = {
        NullAssertPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func nullAssertDecision(
        probeCannotBeNull: Bool, hasMessage: Bool, hasPrimitiveUnbox: Bool, hasValueClassUnbox: Bool
    ) -> NullAssertPlanResult? {
        nullAssertPlanScalarBinding?.call(
            NullAssertPlanInput(
                probeCannotBeNull: probeCannotBeNull, hasMessage: hasMessage,
                hasPrimitiveUnbox: hasPrimitiveUnbox, hasValueClassUnbox: hasValueClassUnbox
            )
        )
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar bindings: a
    /// missing symbol disables only this feature.
    private static let physicalReprScalarBinding: PhysicalReprScalar? = {
        PhysicalReprScalar(resolve: resolveFeatureSymbol)
    }()

    private static let physicalFieldIndexScalarBinding: PhysicalFieldIndexScalar? = {
        PhysicalFieldIndexScalar(resolve: resolveFeatureSymbol)
    }()

    static func physicalReprTag(isStringStruct: Bool) -> LeanBindings.PhysicalRepr? {
        physicalReprScalarBinding?.call(PhysicalReprInput(isStringStruct: isStringStruct))?.repr
    }

    static func physicalFieldIndexTag(field: LeanBindings.StringField) -> UInt8? {
        physicalFieldIndexScalarBinding?.call(PhysicalFieldIndexInput(field: field))?.index
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: the
    /// symbol is resolved once, and a missing symbol disables only this
    /// feature without affecting others.
    private static let signatureVarianceScalarBinding: SignatureVarianceScalar? = {
        SignatureVarianceScalar(resolve: resolveFeatureSymbol)
    }()

    static func signatureVarianceScalar(
        kind: LeanBindings.ArgKind,
        declVariance: LeanBindings.Variance,
        parameterPosition: Bool,
        suppressed: Bool,
        argumentFinal: Bool,
        forcedWildcard: Bool
    ) -> LeanBindings.SigPrefix? {
        signatureVarianceScalarBinding?.call(
            SignatureVarianceInput(
                kind: kind,
                declVariance: declVariance,
                parameterPosition: parameterPosition,
                suppressed: suppressed,
                argumentFinal: argumentFinal,
                forcedWildcard: forcedWildcard
            )
        )?.sigPrefix
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let suspendConversionScalarBinding: SuspendConversionScalar? = {
        SuspendConversionScalar(resolve: resolveFeatureSymbol)
    }()

    static func suspendConversionDecision(
        targetIsSuspendFunction: Bool,
        kind: UInt8,
        isSuspend: Bool,
        nonNull: Bool
    ) -> LeanBindings.ConversionDecision? {
        suspendConversionScalarBinding?.call(SuspendConversionInput(
            targetIsSuspendFunction: targetIsSuspendFunction,
            kind: kind,
            isSuspend: isSuspend,
            nonNull: nonNull
        ))?.decision
    }
}

extension LeanParser {
    private static let thrownChannelPlanScalarBinding: ThrownChannelPlanScalar? = {
        ThrownChannelPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func thrownSlotPlan(hasSlot: Bool, hasResult: Bool, hasCopyTarget: Bool) -> LeanBindings.ThrownChannelPlan.Plan? {
        thrownChannelPlanScalarBinding?.call(ThrownChannelPlanInput(
            hasSlot: hasSlot, hasResult: hasResult, hasCopyTarget: hasCopyTarget
        ))?.plan
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let valueClassReadPlanScalarBinding: ValueClassReadPlanScalar? = {
        ValueClassReadPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func valueClassReadPlan(
        executingConstructorThis: Bool, valueClassReceiver: Bool, nullableUnderlyingReceiver: Bool,
        nullableUnderlyingRepresentation: Bool, primitivePayloadUnbox: Bool,
        nullableReferenceBackedReceiver: Bool, nonNullValueClassReceiver: Bool, receiverAlreadyRawPayload: Bool
    ) -> ValueClassReadPlanResult? {
        valueClassReadPlanScalarBinding?.call(
            ValueClassReadPlanInput(
                executingConstructorThis: executingConstructorThis, valueClassReceiver: valueClassReceiver,
                nullableUnderlyingReceiver: nullableUnderlyingReceiver,
                nullableUnderlyingRepresentation: nullableUnderlyingRepresentation,
                primitivePayloadUnbox: primitivePayloadUnbox,
                nullableReferenceBackedReceiver: nullableReferenceBackedReceiver,
                nonNullValueClassReceiver: nonNullValueClassReceiver,
                receiverAlreadyRawPayload: receiverAlreadyRawPayload
            )
        )
    }
}

// MARK: - ReceiverConstraintFeasibility

extension LeanParser {
    enum ReceiverComparison: UInt8 {
        case accept = 0
        case nominal = 1
        case structural = 2
    }

    static func mergeReceiverBounds(signature: [TypeID], symbol: [TypeID]) -> [TypeID] {
        let bounds = (signature + symbol).map { UInt64(UInt32(bitPattern: $0.rawValue)) }
        let result = requireLeanResult(runScan(ReceiverConstraintBoundsInput(
            bounds: bounds,
            signatureCount: UInt64(signature.count)
        )))
        return result.bounds.map { TypeID(rawValue: Int32(bitPattern: UInt32($0))) }
    }

    static func receiverComparison(
        unresolvedBound: Bool,
        actualHead: SymbolID?,
        targetHead: SymbolID?
    ) -> ReceiverComparison {
        let result = requireLeanResult(bindings?.scalars.receiverConstraintComparison.call(
            ReceiverConstraintComparisonInput(
                unresolvedBound: unresolvedBound ? 1 : 0,
                actualHead: actualHead.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? .max,
                targetHead: targetHead.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? .max
            )
        ))
        return requireLeanResult(ReceiverComparison(rawValue: result.comparison))
    }
}

// MARK: - OnlyInputTypes

extension LeanParser {
    static func satisfiesOnlyInputTypes(
        required: [(variable: TypeVarID, inferred: TypeID)],
        inputConstraints: [VariableConstraint]
    ) -> Bool? {
        func encode(_ operand: ConstraintOperand) -> UInt64 {
            switch operand {
            case let .type(type):
                return UInt64(UInt32(bitPattern: type.rawValue))
            case let .variable(variable):
                return (1 << 32) | UInt64(UInt32(bitPattern: variable.rawValue))
            }
        }

        var words: [UInt64] = []
        words.reserveCapacity((required.count + inputConstraints.count) * 2)
        for (variable, inferred) in required {
            words.append(UInt64(UInt32(bitPattern: variable.rawValue)))
            words.append(UInt64(UInt32(bitPattern: inferred.rawValue)))
        }
        for constraint in inputConstraints {
            words.append(encode(constraint.left))
            words.append(encode(constraint.right))
        }
        guard let result = runScan(OnlyInputTypesInput(words: words, requiredCount: UInt64(required.count))),
              result.valid
        else { return nil }
        return result.accepted
    }
}

// MARK: - UnsafeVarianceSymbols

extension LeanParser {
    private typealias ExchangeUnsafeVarianceWord = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt64) -> UInt64
    private typealias CollectUnsafeVarianceSymbols = @convention(c) (
        UInt32, UnsafeMutableRawPointer, ExchangeUnsafeVarianceWord
    ) -> UInt64

    private static let unsafeVarianceSymbolsEntry = featureSymbol(
        "kswiftk_lean_parser_unsafe_variance_symbols", as: CollectUnsafeVarianceSymbols.self
    )

    private final class UnsafeVarianceSource {
        private enum Request: UInt8 {
            case loadReference = 0
            case loadResolvedType = 1
            case child = 2
            case resolve = 3
            case isLocal = 4
            case record = 5
        }

        private let arena: ASTArena
        private let types: TypeSystem
        private let localSymbols: Set<SymbolID>
        private let resolve: (TypeRefID) -> TypeID?
        private var children: [UInt64] = []
        private(set) var result: Set<SymbolID> = []

        init(arena: ASTArena, types: TypeSystem, localSymbols: Set<SymbolID>, resolve: @escaping (TypeRefID) -> TypeID?) {
            self.arena = arena
            self.types = types
            self.localSymbols = localSymbols
            self.resolve = resolve
        }

        func exchange(_ request: UInt8, _ word: UInt64) -> UInt64 {
            switch Request(rawValue: request) {
            case .loadReference:
                return loadReference(TypeRefID(rawValue: Self.rawID(word)))
            case .loadResolvedType:
                return loadResolvedType(TypeID(rawValue: Self.rawID(word)))
            case .child:
                return children[Int(word)]
            case .resolve:
                return resolve(TypeRefID(rawValue: Self.rawID(word))).map { Self.idWord($0.rawValue) } ?? UInt64.max
            case .isLocal:
                return localSymbols.contains(SymbolID(rawValue: Self.rawID(word))) ? 1 : 0
            case .record:
                result.insert(SymbolID(rawValue: Self.rawID(word)))
                return 0
            case nil:
                preconditionFailure("Invalid Lean unsafe variance request: \(request)")
            }
        }

        // Bit 63 marks an annotation or parameter. Bit 62 marks UnsafeVariance or a captured parameter.
        // For branches the word is the child count. Lean copies the children before querying another node.
        private func loadReference(_ id: TypeRefID) -> UInt64 {
            guard let typeRef = arena.typeRef(id) else { return 0 }
            switch typeRef {
            case let .annotated(base, annotations):
                let isUnsafe = annotations.contains { KnownCompilerAnnotation.unsafeVariance.matches($0.name) }
                return (1 << 63) | (isUnsafe ? 1 << 62 : 0) | Self.idWord(base.rawValue)
            case let .functionType(contextReceivers, receiver, params, returnType, _, _):
                children = contextReceivers.map { Self.idWord($0.rawValue) }
                if let receiver {
                    children.append(Self.idWord(receiver.rawValue))
                }
                children.append(contentsOf: params.map { Self.idWord($0.rawValue) })
                children.append(Self.idWord(returnType.rawValue))
            case let .intersection(parts):
                children = parts.map { Self.idWord($0.rawValue) }
            case .named, .qualifiedNamed:
                children = (typeRef.namedType?.args ?? []).map { argument in
                    switch argument {
                    case let .invariant(inner), let .out(inner), let .in(inner): Self.idWord(inner.rawValue)
                    case .star: UInt64.max
                    }
                }
            }
            return UInt64(children.count)
        }

        private func loadResolvedType(_ id: TypeID) -> UInt64 {
            switch types.kind(of: id) {
            case let .typeParam(parameter):
                return (1 << 63) | (parameter.capture == nil ? 0 : 1 << 62) | Self.idWord(parameter.symbol.rawValue)
            case let .classType(nominal):
                children = types.allTypeArguments(for: nominal).map { argument in
                    switch argument {
                    case let .invariant(inner), let .out(inner), let .in(inner): Self.idWord(inner.rawValue)
                    case .star: UInt64.max
                    }
                }
            case let .functionType(function):
                children = function.contextReceivers.map { Self.idWord($0.rawValue) }
                if let receiver = function.receiver {
                    children.append(Self.idWord(receiver.rawValue))
                }
                children.append(contentsOf: function.params.map { Self.idWord($0.rawValue) })
                children.append(Self.idWord(function.returnType.rawValue))
            case let .kClassType(kClass):
                children = [Self.idWord(kClass.argument.rawValue)]
            case let .intersection(parts):
                children = parts.map { Self.idWord($0.rawValue) }
            default:
                return 0
            }
            return UInt64(children.count)
        }

        private static func idWord(_ raw: Int32) -> UInt64 {
            UInt64(UInt32(bitPattern: raw))
        }

        private static func rawID(_ word: UInt64) -> Int32 {
            Int32(bitPattern: UInt32(truncatingIfNeeded: word))
        }
    }

    static func unsafeVarianceSymbols(
        in root: TypeRefID,
        arena: ASTArena,
        types: TypeSystem,
        localSymbols: Set<SymbolID>,
        resolve: @escaping (TypeRefID) -> TypeID?
    ) -> Set<SymbolID> {
        let collect = requireLeanResult(unsafeVarianceSymbolsEntry)
        let source = UnsafeVarianceSource(arena: arena, types: types, localSymbols: localSymbols, resolve: resolve)
        let status = withExtendedLifetime(source) {
            collect(UInt32(bitPattern: root.rawValue), Unmanaged.passUnretained(source).toOpaque()) { context, request, word in
                Unmanaged<UnsafeVarianceSource>.fromOpaque(context).takeUnretainedValue().exchange(request, word)
            }
        }
        precondition(status == 0, "Lean unsafe variance symbol collection failed")
        return source.result
    }
}

// MARK: - SnapshotTypeReference

extension LeanParser {
    private static let snapshotTypeReferenceBinding = SnapshotTypeReferenceScalar(resolve: resolveFeatureSymbol)

    static func snapshotTypeReference(
        _ kind: SnapshotTypeDiscriminator, availableFields: UInt16, captured: Bool
    ) -> SnapshotTypeDiscriminator? {
        guard let result = snapshotTypeReferenceBinding?.call(SnapshotTypeReferenceInput(
            discriminator: kind.rawValue, availableFields: availableFields, captured: captured ? 1 : 0
        )) else {
            preconditionFailure("Lean snapshot type reference decision is unavailable")
        }
        if result.discriminator == 0 { return nil }
        guard let discriminator = SnapshotTypeDiscriminator(rawValue: result.discriminator) else {
            preconditionFailure("Lean returned an unknown snapshot type discriminator")
        }
        return discriminator
    }
}

// MARK: - QualifiedClassReference

enum QualifiedClassReferenceLookup: UInt64 {
    case scope = 0
    case packagePath = 1
    case classifierPath = 2
}

enum QualifiedClassReferenceCandidate: UInt8 {
    case ignored = 0
    case package = 1
    case classifier = 2
    case value = 3
    case blocker = 4

    init(_ kind: SymbolKind) {
        switch kind {
        case .function, .constructor: self = .ignored
        case .package: self = .package
        case .class, .interface, .object, .enumClass, .annotationClass: self = .classifier
        case .property, .field, .backingField, .local, .valueParameter: self = .value
        case .typeAlias, .typeParameter, .label: self = .blocker
        }
    }
}

enum QualifiedClassReferenceDecision: Equatable {
    case lookupPackagePath
    case appendPackage
    case bindClassifier(Int)
    case useValue
    case reject
}

extension LeanParser {
    static func qualifiedClassReference(
        _ lookup: QualifiedClassReferenceLookup,
        candidates: [QualifiedClassReferenceCandidate],
        shadowed: Bool = false
    ) -> QualifiedClassReferenceDecision? {
        guard let result = runScan(QualifiedClassReferenceInput(
            bytes: candidates.map(\.rawValue),
            lookup: lookup.rawValue,
            shadowed: shadowed ? 1 : 0
        )), result.words.count == 2 else { return nil }

        switch (result.words[0], result.words[1]) {
        case (0, 0): return .lookupPackagePath
        case (1, 0): return .appendPackage
        case let (2, index) where index < candidates.count: return .bindClassifier(Int(index))
        case (3, 0): return .useValue
        case (4, 0): return .reject
        default: return nil
        }
    }
}

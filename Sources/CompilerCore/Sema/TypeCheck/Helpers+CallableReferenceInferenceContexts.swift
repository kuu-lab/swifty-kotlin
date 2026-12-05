extension TypeCheckHelpers {
    func lexicalTypeParameterSymbols(in ctx: TypeInferenceContext) -> Set<SymbolID> {
        (ctx.scope as? BaseScope)?.lexicalTypeParameterSymbols() ?? []
    }

    func callableReferenceExpectedTypeHasInferenceParameters(
        _ type: TypeID,
        inferenceParameters: Set<SymbolID>,
        sema: SemaModule
    ) -> Bool {
        guard !inferenceParameters.isEmpty else { return false }
        return callableReferenceInferenceContext(
            type, inferenceParameters: inferenceParameters, types: sema.types, normalize: true
        ).contains
    }

    func postponedCallableReferenceReturnTypeParameter(
        _ type: TypeID?, inferenceParameters: Set<SymbolID>, sema: SemaModule
    ) -> SymbolID? {
        guard let type, !inferenceParameters.isEmpty else { return nil }
        let result = callableReferenceInferenceContext(
            type, inferenceParameters: inferenceParameters, types: sema.types, normalize: false
        )
        return UInt32(exactly: result.postponed).map { SymbolID(rawValue: Int32(bitPattern: $0)) }
    }

    private func callableReferenceInferenceContext(
        _ type: TypeID, inferenceParameters: Set<SymbolID>, types: TypeSystem, normalize: Bool
    ) -> CallableReferenceInferenceContextResult {
        var graph = CallableReferenceTypeGraph(types: types, normalize: normalize)
        graph.encode(type)
        let parameters = inferenceParameters.map { UInt64(UInt32(bitPattern: $0.rawValue)) }
        let result = requireLeanResult(LeanParser.runScan(CallableReferenceInferenceContextInput(
            words: graph.nodes + graph.children + parameters,
            nodeWordCount: UInt64(graph.nodes.count),
            childCount: UInt64(graph.children.count)
        )))
        precondition(result.valid, "The bundled Lean library rejected a callable reference type graph.")
        return result
    }
}

private struct CallableReferenceTypeGraph {
    private enum Kind: UInt64 {
        case leaf = 0
        case parameter = 1
        case capturedParameter = 2
        case composite = 3
        case function = 4
    }

    let types: TypeSystem
    let normalize: Bool
    private(set) var nodes: [UInt64] = []
    private(set) var children: [UInt64] = []
    private var indices: [TypeID: UInt64] = [:]

    init(types: TypeSystem, normalize: Bool) {
        self.types = types
        self.normalize = normalize
    }

    // Nodes are written after their children. Each composite stores the end of its
    // child range, and a function stores its return type as the final child.
    @discardableResult
    mutating func encode(_ type: TypeID) -> UInt64 {
        let type = normalize ? types.makeNonNullable(type) : type
        if let index = indices[type] { return index }

        let kind: Kind
        let payload: UInt64
        switch types.kind(of: type) {
        case let .typeParam(parameter):
            kind = parameter.capture == nil ? .parameter : .capturedParameter
            payload = UInt64(UInt32(bitPattern: parameter.symbol.rawValue))
        case let .classType(classType):
            kind = .composite
            payload = encodeChildren(types.allTypeArguments(for: classType).compactMap { argument in
                switch argument {
                case let .invariant(inner), let .out(inner), let .in(inner): inner
                case .star: nil
                }
            })
        case let .functionType(function):
            kind = .function
            var components = function.contextReceivers
            if let receiver = function.receiver { components.append(receiver) }
            components.append(contentsOf: function.params)
            components.append(function.returnType)
            payload = encodeChildren(components)
        case let .kClassType(kClassType):
            kind = .composite
            payload = encodeChildren([kClassType.argument])
        case let .intersection(members):
            kind = .composite
            payload = encodeChildren(members)
        default:
            kind = .leaf
            payload = 0
        }

        let index = UInt64(nodes.count / 2)
        nodes.append(kind.rawValue)
        nodes.append(payload)
        indices[type] = index
        return index
    }

    private mutating func encodeChildren(_ types: [TypeID]) -> UInt64 {
        let childIndices = types.map { encode($0) }
        children.append(contentsOf: childIndices)
        return UInt64(children.count)
    }
}

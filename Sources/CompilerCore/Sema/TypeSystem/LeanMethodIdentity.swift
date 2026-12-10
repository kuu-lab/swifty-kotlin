enum LeanMethodIdentity {
    private typealias Read = @convention(c) (
        UnsafeMutableRawPointer, UInt8, UInt32, UInt32, Int
    ) -> UInt64
    private typealias Match = @convention(c) (
        UnsafeMutableRawPointer, Read, UInt32, UInt32, UInt8
    ) -> UInt8

    private static let match = requireLeanResult(
        LeanParser.featureSymbol("kswiftk_lean_method_identity", as: Match.self)
    )

    static func matches(
        _ candidate: TypeID, _ interface: TypeID, types: TypeSystem, allowTypeParameterWildcards: Bool
    ) -> Bool {
        var input = Input(types: types)
        let result = withUnsafeMutablePointer(to: &input) {
            match(
                $0, read, UInt32(bitPattern: candidate.rawValue), UInt32(bitPattern: interface.rawValue),
                allowTypeParameterWildcards ? 1 : 0
            )
        }
        precondition(result <= 1, "Lean method identity comparison failed")
        return result == 1
    }

    private struct Input {
        let types: TypeSystem
        var cachedVariances: (symbol: SymbolID, values: [TypeVariance])?

        func normalizedNominalSymbol(_ symbol: SymbolID) -> SymbolID {
            guard let symbols = types.symbolTable else { return symbol }
            return types.actualTypeAliasTargetNominalSymbol(for: symbol, symbols: symbols) ?? symbol
        }

        mutating func variance(for symbol: SymbolID, at index: Int) -> TypeVariance {
            let variances: [TypeVariance]
            if let cachedVariances, cachedVariances.symbol == symbol {
                variances = cachedVariances.values
            } else {
                variances = types.nominalTypeParameterVariances(for: symbol)
                cachedVariances = (symbol, variances)
            }
            return index < variances.count ? variances[index] : .invariant
        }
    }

    // These tags are read by ParserProofs.Runtime.MethodIdentity.
    private enum Field: UInt8 {
        case shape = 0
        case identity = 1
        case functionCount = 2
        case functionChild = 3
        case nominalCount = 4
        case projection = 5
        case kClassChild = 6
    }

    private enum Shape: UInt64 {
        case unsupported = 0
        case unit = 1
        case primitive = 2
        case any = 3
        case nothing = 4
        case string = 5
        case typeParameter = 6
        case function = 7
        case nominal = 8
        case kClass = 9

        func encoded(_ nullability: Nullability, suspend: Bool = false, hasReceiver: Bool = false) -> UInt64 {
            let nullable: UInt64 = switch nullability {
            case .nonNull: 0
            case .nullable: 1
            case .platformType: 2
            }
            return rawValue | (nullable << 8) | (suspend ? 1 << 10 : 0) | (hasReceiver ? 1 << 11 : 0)
        }
    }

    private static let read: Read = { state, field, id, peer, index in
        let input = state.assumingMemoryBound(to: Input.self)
        let types = input.pointee.types
        let kind = types.kind(of: TypeID(rawValue: Int32(bitPattern: id)))

        let field = Field(rawValue: field)
        switch field {
        case .shape:
            return shape(of: kind)
        case .identity:
            let other = types.kind(of: TypeID(rawValue: Int32(bitPattern: peer)))
            return sameIdentity(kind, other, input: input.pointee) ? 1 : 0
        case .functionCount, .functionChild:
            guard case let .functionType(function) = kind else { preconditionFailure("Expected a function type") }
            switch (field, peer) {
            case (.functionCount, 0): return UInt64(function.contextReceivers.count)
            case (.functionCount, 2): return UInt64(function.params.count)
            case (.functionCount, 4): return UInt64(function.throws.count)
            case (.functionChild, 0): return bits(of: function.contextReceivers[index])
            case (.functionChild, 1): return bits(of: function.receiver!)
            case (.functionChild, 2): return bits(of: function.params[index])
            case (.functionChild, 3): return bits(of: function.returnType)
            case (.functionChild, 4): return bits(of: function.throws[index])
            default: preconditionFailure("Invalid method identity function field")
            }
        case .nominalCount:
            guard case let .classType(nominal) = kind else { preconditionFailure("Expected a nominal type") }
            return UInt64(nominal.args.count)
        case .projection:
            guard case let .classType(nominal) = kind,
                  case let .classType(candidate) = id == peer ? kind : types.kind(of: TypeID(rawValue: Int32(bitPattern: peer)))
            else { preconditionFailure("Expected nominal types") }
            let variance = input.pointee.variance(for: candidate.classSymbol, at: index)
            switch types.composedProjection(declarationVariance: variance, useSite: nominal.args[index]) {
            case let .invariant(type): return bits(of: type)
            case let .out(type): return (1 << 32) | bits(of: type)
            case let .in(type): return (2 << 32) | bits(of: type)
            case .star: return 3 << 32
            case .invalid: return 4 << 32
            }
        case .kClassChild:
            guard case let .kClassType(kClass) = kind else { preconditionFailure("Expected a KClass type") }
            return bits(of: kClass.argument)
        case nil:
            preconditionFailure("Invalid method identity field")
        }
    }

    private static func shape(of kind: TypeKind) -> UInt64 {
        switch kind {
        case .error, .intersection: Shape.unsupported.rawValue
        case .unit: Shape.unit.encoded(.nonNull)
        case .nullableUnit: Shape.unit.encoded(.nullable)
        case .platformUnit: Shape.unit.encoded(.platformType)
        case let .primitive(_, nullability): Shape.primitive.encoded(nullability)
        case let .any(nullability): Shape.any.encoded(nullability)
        case let .nothing(nullability): Shape.nothing.encoded(nullability)
        case let .stringStruct(nullability): Shape.string.encoded(nullability)
        case let .typeParam(parameter): Shape.typeParameter.encoded(parameter.nullability)
        case let .functionType(function):
            Shape.function.encoded(function.nullability, suspend: function.isSuspend, hasReceiver: function.receiver != nil)
        case let .classType(nominal): Shape.nominal.encoded(nominal.nullability)
        case let .kClassType(kClass): Shape.kClass.encoded(kClass.nullability)
        }
    }

    private static func sameIdentity(_ lhs: TypeKind, _ rhs: TypeKind, input: Input) -> Bool {
        switch (lhs, rhs) {
        case let (.primitive(lhs, _), .primitive(rhs, _)): lhs == rhs
        case let (.typeParam(lhs), .typeParam(rhs)): lhs.symbol == rhs.symbol && lhs.capture == rhs.capture
        case let (.classType(lhs), .classType(rhs)):
            input.normalizedNominalSymbol(lhs.classSymbol) == input.normalizedNominalSymbol(rhs.classSymbol)
        default: preconditionFailure("Expected types with a method identity")
        }
    }

    private static func bits(of type: TypeID) -> UInt64 {
        UInt64(UInt32(bitPattern: type.rawValue))
    }
}
